#version 440
// What a paused spread lies on: its own colours, blurred past recognition. Black and white pages have
// none to give, so they borrow the volume cover's.
layout(location=0) in vec2 qt_TexCoord0;
layout(location=0) out vec4 fragColor;
layout(std140,binding=0) uniform buf {
    mat4 qt_Matrix;
    float qt_Opacity;
    float covered;   // 1 once there is a cover to borrow from
} u;
layout(binding=1) uniform sampler2D art;
layout(binding=2) uniform sampler2D cover;
void main() {
    // The cover is tall and the window wide: its middle band fills the view.
    vec2 uv=qt_TexCoord0, band=vec2(uv.x,.5+(uv.y-.5)*.45);
    vec3 page=vec3(0.), jacket=vec3(0.);
    float sum=0.;
    for (int i=-2;i<=2;++i) for (int j=-2;j<=2;++j) {
        vec2 o=vec2(i,j);
        float w=exp(-dot(o,o)/2.4);
        page+=w*texture(art,clamp(uv+o*vec2(.0625,.0833),.02,.98)).rgb;
        jacket+=w*texture(cover,clamp(band+o*vec2(.0625,.0417),.02,.98)).rgb;
        sum+=w;
    }
    float colour=0.;
    for (int i=0;i<6;++i) for (int j=0;j<4;++j) {
        vec3 c=texture(art,(vec2(i,j)+.5)/vec2(6.,4.)).rgb;
        colour+=(max(c.r,max(c.g,c.b))-min(c.r,min(c.g,c.b)))/24.;
    }
    vec3 c=mix(page,jacket,u.covered*(1.-smoothstep(.05,.11,colour)))/sum;
    c=max(vec3(0.),mix(vec3(dot(c,vec3(.299,.587,.114))),c,1.7))*.62;
    fragColor=vec4(c,1.)*u.qt_Opacity;
}
