.pragma library

const origin = "https://colosseum-universe-art.colosseum-watchparty-relay.workers.dev"
// Worker assets are immutable. Keep these filenames paired with the publisher's manifest keys.
const publishedAssets = {
    "avatar": {
        "case-compact.webp": "d9dfa285bb969dd0160a0324c9afb6a89cabeac6cfac94995b8c5506c4afd6d2.webp",
        "case.webp": "c6d29aa7da060490634502e0b0bb213afbe7ce9e0910f4b288ad84a29a72bcb0.webp",
        "elements-and-lotus.webp": "8e442b91765217ded89484aa18710e4e6bf819820ef8ead32bb13ed816a1042b.webp",
        "nickelodeon.webp": "cfce4de9d73161c2c4ad7b63a09337247c62267eedc22da34f68b137b5501bbe.webp",
        "wordmark.webp": "1ad55c6503e6346a9df0a7ff61e16e4106211ff606ea2e35d41f5e68d55c01f1.webp"
    },
    "dcau": {
        "spine.png": "1a216fe4002d3a5811065d2b413018eb2a4a847aae7113c792507d5672a230e4.png"
    },
    "studio-ghibli": {
        "spine.webp": "177f3315a159ecd9b2c9f1261e33772555ae80f155157bee43f0e22517a11e75.webp"
    },
    "the-witcher": {
        "spine.webp": "bd09a5f4c3d9f50f21881f812ab9ccc82daa4b63bb3d64e62587cc0bfbba021b.webp"
    },
    "wizarding-world": {
        "spine.webp": "54b16170eae425e9a28c62d9e8843e1c1d14bb126be302648fa1f8417e364d22.webp"
    },
    "dragon-ball": {
        "spine.webp": "275a2689ed21571142c613d3bf81a389a7205ff1c031cd32df6317d2a1a5afa0.webp"
    },
    "dune": {
        "spine.png": "e6fec09691caa9e36497dd3d8a5cb25f32e533f856c41f443daa673894c98258.png"
    },
    "jurassic-park": {
        "paper.webp": "95999cdb0ad3df71d72e137ce499affa917c3846b96bcf33e7bd5110e294c15c.webp",
        "publisher.webp": "654b3a50cb83d3ded91871c31c7199c366910c80abe915997f9eeab6cea22bc2.webp",
        "skull.webp": "5ffc2fa7820883929b9fa5a483fc6c1432b5e83c4c0989c170cbefbb0fbed26e.webp"
    },
    "middle-earth": {
        "cloth-spine.png": "b724b7c564667e9c8f2b4241783c21b03cb23dc4fcff005fe911c6d2a41501ca.png",
        "ring-and-eye.png": "c4bdefb1ca575e478541c659dfdea8a915700e74b627d85b54e14602e4e8f0b2.png",
        "tolkien-monogram.png": "3ff4043100d09e026f49b661922fe56dd04d47ebfaad17f58a110648ec31ae55.png"
    },
    "westeros": {
        "author.png": "175be3eced82e750c2807f1f3e283cf21c7efea161369d867e8f63252064b483.png",
        "dragon.png": "17cf4b9c6d1dcca44dd28042fe5b222e9a2ff8ac4c297eb6c6852b01323caac3.png",
        "paper.webp": "6f7791084ae98c182d1e1920bda28a38081419a916b17ccb3183edcee0ca2410.webp",
        "publisher.png": "1fd24d930040a6bcf814a67f9fcd6fbffca1ed74890c3fd0c2c913d05a9db181.png",
        "wordmark.png": "d73779b83aa665005615e9c89e42f17a26d9bd57bd3ec06f3538358f3c6fbc78.png"
    },
    "percy-jackson": {
        "binding.webp": "e8ae73ac0568d78f69aef307b3bf731fc49ff548bb0cad1f356088733b7d21d1.webp",
        "divider.webp": "f11165c272a0122c71b760a0601afe3a9df4ad3c12c6ccdeed5655860e335933.webp",
        "hyperion.webp": "2ec113d3b7eb93adc1141894792753c589fd0785855de82ef223f9caf60eac68.webp",
        "riordan.webp": "1396f54cb763bd794fa5ae8052e6f5dae592398fbab2906e54118d1eabf4ba2c.webp",
        "trident.webp": "23a7cf8cab5ac20c1875f54675acd8753c0b15e8ff90b350d1085911f5a7759d.webp",
        "wordmark.webp": "7c0bd39844dee57777b6d87663cc2c751d0ff60042d80b1e0febb422c96b4ffc.webp"
    },
    "james-bond": {
        "007.webp": "8a80ebb60c8710f3965ee6267d077e5d689b9f43d9c8eb3581ccc08c7631fe1b.webp",
        "case.webp": "1908cdd4bbf6b721d5adda3ca0b8a42da8fcc0a776a417eaa0d7dabb021c5306.webp",
        "spiral.webp": "8653a2530455362fd2d22d7ddc7422a86570b64ee71070e66c5a9cda53c7404a.webp"
    },
    "star-trek": {
        "delta.webp": "1fcb5ee4e76fb3fa388786d035161d1560cd11cc44b231be7ab0e01bc2bd0f10.webp",
        "enterprise.webp": "62d12f4bccb17f275f9a2ee73824830aba24e7eee6b01a059db755da84fcdf21.webp",
        "silver.webp": "5ffc1df29b5450dbeda3e9d02d404e4e890b9abce919513f9f7b27efa1eef191.webp",
        "wordmark.webp": "6b4f0793e0263afcd37dac14f154c2645bb985c7e860b2b680a805a8272b1bde.webp"
    },
    "slough-house": {
        "author.webp": "d7c3a7c0e96632b8c15ea36d6082221c8e575423b7a82f027227ae7639b0eca9.webp",
        "binding.webp": "70f16ccf6524c6481c45f2e4ff17b29bf42be81f59c758b6edfe7bae0298782c.webp",
        "imprint.webp": "8ae03f405434516d00118b4f75095c625e8c86ce241d7a0626bce6dd92881a62.webp",
        "title.webp": "95237382966351a5acc05906c37cad33a7fe8d6829490fb3889425bb5cbe9e44.webp"
    },
    "sherlock-holmes": {
        "glass.webp": "75bd18f54663d3f12de3017619f66d1a955435a58eef7e31d2d2f866e6ca3fd4.webp",
        "hat.webp": "21ef935dde8b2bceba94e9948e857676514811fc668ef77494792ed68e1027a7.webp",
        "leather.webp": "75d7645bdec6350073c252deab407bbdce2e295f4acca0639eaa26a151251ce6.webp",
        "pipe.webp": "c55eeb10256b75f32318d35d33e3886bd9ee59773a433b0395173b214958ba6e.webp"
    },
    "naruto": {
        "author.webp": "363f7401225469d59e8a733414ec070a836e3330c0f3610ae98991ce95c59401.webp",
        "binding.webp": "b08dc4c8bc25dc054898da986de37fac6dbdf3fa2256d4ab6208f6941f89befb.webp",
        "jump.webp": "9c3c1c0378045b605df1caacdac6414c50aa85c521eab14e31f7695c58ca3488.webp",
        "leaf.webp": "3e57e5cd7adbdc42590cb5b8cc1c79490b4ce74acf765d0c717aca25e3b117cf.webp",
        "naruto.webp": "5ffc2207fab2ea547cb73118457843f4ad9ee5b05f473b34b91d372ee00ca958.webp",
        "viz.webp": "b4dcb73824513f7701a4dd74e34ee6146b2c67f9d4613184f3ee7de8031672c0.webp",
        "wordmark.webp": "8415fd49bded9bff9460c4ab2ab17b577545a8ceac4f796bb048a1a5b643ed8d.webp"
    },
    "one-piece": {
        "binding.webp": "8f87215ba88ad065098e2873514155bf013a3874c3813319ce1fd0ccf770fd53.webp",
        "jump.webp": "a325ff843fff90505235be8d094557a049f2c07efa728fb4648dbaacb28216b8.webp",
        "luffy.webp": "cbc3ca40732955249762186ddf71f3bf8a4e7dfa2efc5e64001304553d5a4c9c.webp",
        "oda.webp": "c05bb03dff79fbaf4892efe8e14ba894413b576c40558602f8a0d05bb8120922.webp",
        "odyssey.webp": "2b91981e2dc71cdf873612738f3b131d57001bac6a81418260e154b6cf275925.webp",
        "viz.webp": "079333f738917098cf9c275fa7ffadff4afee4bdab425788bd2514b6ec269f1e.webp",
        "wordmark.webp": "6b123afaf1d7cb7bffbacc497fdeb613078911cd3d8da4194d931a1838e655e0.webp"
    }
}

function urls(franchise, content) {
    const published = publishedAssets[franchise]
    const resolved = {}
    if (!published) return resolved
    const hasArtworkIndex = content && typeof content.artworkUrl === "function" && content.artworkGeneration > 0
    for (const file in published) {
        const key = "assets/universes/hall/" + franchise + "/" + file
        const managed = hasArtworkIndex ? content.artworkUrl(key) : ""
        resolved[key] = managed || origin + "/assets/content/" + published[file]
    }
    return resolved
}
