.pragma library

const origin = "https://colosseum-universe-art.colosseum-watchparty-relay.workers.dev"
// Worker assets are immutable. Keep these filenames paired with the publisher's manifest keys.
const publishedAssets = {
    "attack-on-titan": {
        "author.webp": "0778801ea7074b5256459736c3db0f3a41a925d10ebf22e454f25d1f7655365e.webp",
        "board.webp": "4e9f5d674097e04acc7dc2196e087736011fac3c53cbd0239a92a8f630c42596.webp",
        "kc.webp": "05d9afec6bce259dd463549bdb5eaa721a345d7b3628234539bfe2e5b548acc5.webp",
        "title.webp": "ea7344d466f62cd7e86fa463ab60c30920d288d5ab0d13fd06b918381aa1bc94.webp",
        "wings.webp": "70dad0e5ad52dba0e7e168d59360c766dd80932d6eadeff5991ff5d380c43f2e.webp"
    },
    "avatar": {
        "case-compact.webp": "d9dfa285bb969dd0160a0324c9afb6a89cabeac6cfac94995b8c5506c4afd6d2.webp",
        "case.webp": "c6d29aa7da060490634502e0b0bb213afbe7ce9e0910f4b288ad84a29a72bcb0.webp",
        "elements-and-lotus.webp": "8e442b91765217ded89484aa18710e4e6bf819820ef8ead32bb13ed816a1042b.webp",
        "nickelodeon.webp": "cfce4de9d73161c2c4ad7b63a09337247c62267eedc22da34f68b137b5501bbe.webp",
        "wordmark.webp": "1ad55c6503e6346a9df0a7ff61e16e4106211ff606ea2e35d41f5e68d55c01f1.webp"
    },
    "dexter": {
        "field.webp": "287eda43cb3b41f40cba8da15be8203eac2b050870c9448a93572204f456f721.webp",
        "field-compact.webp": "a9023856944792c8d4fe31234b69bb05d7d7d579466b44ef15b97d809db2009a.webp",
        "showtime.webp": "d2b550b6d6a91b1bf590e1ce2f48233ff4a6ce8f92446d421d4a762d77545b61.webp",
        "portrait.webp": "719b087a1b737c83b3fb975d0d182b610996e646d2b3c3781df866465f55a070.webp",
        "title.webp": "a254ebd2061d892eb9ed2d92b6a68215b96f4a5abff3c4008ca153da43f9e4ef.webp",
        "media.webp": "4825971c20ee2d2baa25a404acefc66970b5da70b8ef5264b36dab7950081c99.webp"
    },
    "dcau": {
        "field.webp": "5afc670d2810a26ba61d6a552619a3398cb3d80dccecbf42685337dd6d20a1b5.webp",
        "field-compact.webp": "664d21fe8a250783bdadb4ab0d8183953024a287271edf489d929112fe869bb1.webp",
        "superman.webp": "6cbb7da3db64abb4de4d6e7f378f7da808650d87866e0c927d2d9a805dd05b66.webp",
        "steel-title.webp": "a44eb6a7ac225d1755fad2698d8bd55dda27e2906d507dd6971a6290ff5b56fa.webp",
        "batman.webp": "16cec8fb37e5d2c11a6b00666dc563e700a5d5460e970c44e4d0bf3e07381228.webp",
        "publisher.webp": "4eb552ed5f19c0634550bdb829b6871abc64009af14689d8f85af0443beb7170.webp"
    },
    "studio-ghibli": {
        "blue-character.webp": "7b0914c7f0333d00f11da1ef8ec0ffe1e99a830c93636c3836f89c6ad9959d59.webp",
        "canal.webp": "2701c74bffef48eaa175f349a2a1d8c5d1f6d3b4f57f23876319397c8283f904.webp",
        "chihiro.webp": "2b6eaac5ba7a2997fff9c4e12410f26e2ebe0b8b4561c4b3540e64d40b29b031.webp",
        "cream-title.webp": "e53eb7c975890602c7172fcdd22884bd6b5b17deaeefa6a1dcbbe6363bd285c7.webp",
        "disc.webp": "e7df97ca52989d37cd62f4e07ac579995a9178438a835eaa65b24eec49856a18.webp",
        "field-compact.webp": "d3834eeab3a1d7fc7daa32c05accf78b648f72aed32faefce8b668451bfc895e.webp",
        "field.webp": "504766ccbe96f9bdc9eb831560561b420e22be42b3a1775ba9a8e3bab56decf1.webp"
    },
    "the-witcher": {
        "saga-board.webp": "f0c3b4e46645c489f82cab6dbea9569027071dd2a0c7e9b6047dff24d62c67cd.webp",
        "saga-left.webp": "d60c49f8146fd45f299813cf3f7c29e457af4c1d2db9711416c2b5fe8abdc8fb.webp",
        "saga-title.webp": "31dc636cbb2f94a3ef261aed1e4c615eba5d2ac125c64dcfcda19963fef68bd7.webp",
        "saga-emblem.webp": "379d52e0550bc0dabc8527adee4a7ebd6f784a03b2a8f98035d4ed25bfac2888.webp"
    },
    "wizarding-world": {
        "field.webp": "5276632f3218daf78e199fbfd1dedf176dfd548c5a1de88f82f4823c1f3ddf7a.webp",
        "field-compact.webp": "e677a8fc9d522d491607d519af935530a6e44030dc191e7452d8c6cf4324902c.webp",
        "rowling.webp": "73592b2ffed0111f669d129accaa0384dfcf2fd32a05b9e1835ee7feab42d044.webp",
        "title.webp": "c25ef2c764a7b219b4cc452c0b0114c30f533a0ac64ee7610ebd5d2937d07f3c.webp",
        "hogwarts.webp": "06a7e2912e47868d084988344bbde4eb4b84db5c399eef1a5b52cb18c8f47232.webp"
    },
    "dragon-ball": {
        "field.webp": "cdf9a241dc7e8986580031d55d7e97957057b31015252cb2a3fa53f7957187f9.webp",
        "field-compact.webp": "d1f4eaed608ecae0a9b58179657db9dd1ccc7ba4153d3d547f8757fb761294ad.webp",
        "jump.webp": "876b702424756a29192ba77947c3399f395524a251757d795a6ee0cdd3efc14c.webp",
        "title.webp": "d87be77d73261c38dfef3c233e9c6d921a43254b43f2a6a7c61af63ca9ede681.webp",
        "toriyama.webp": "33c0022fc8b96f9ba9f79a52ea4589136fe2bebc4b0476e8fec76f4c0e73f95d.webp",
        "shenron.webp": "d801a18a58f65309f3d3e3d0e9753aa0c2365185a56ace9500afab98466b7d72.webp",
        "viz.webp": "e3ca315032f197b3fb39a99cf42f192f475177f1753c166151e724243d56c15b.webp"
    },
    "dune": {
        "field.webp": "56c599dd02480cf6f5a8401171c4c7a54b079e2ee5662c1c468fcf1a70dc63a5.webp",
        "field-compact.webp": "603edcba94da358c1ba71a4408d8016fbbccfbb2726235056e129d6f7358df5b.webp",
        "herbert.webp": "9244d39b4f585275346897854528c151187fcb788b839442f39acb7800b7d356.webp",
        "d.webp": "397d5aae540b746901c05ee49365d381edb188eab7d8a35cba6888e5c5ee75ab.webp",
        "u.webp": "013732d6682ceba5da58066d6b63ed6ef6c81972a0de3a72500e2fc2a174c5b5.webp",
        "n.webp": "4437c94339ef04133b19606730910e4a7ce7c01061e3705609ae3934b7581a35.webp",
        "e.webp": "4fc5eda6edeaed2220f65061f76d22b2c9b9a552685679a789dd3585d8cdbb44.webp",
        "ace.webp": "2e64183f53c6fc62ad68b7c0cd97a64a2eec5481de4e601b8fd14aec98907c76.webp"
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
        "field-compact.webp": "5c9a0a8d1e0c177353ea35fdbda9eb943f0f8cf1a2895e9b546d661d39cf24d4.webp",
        "field.webp": "cc9eb38572341b6e8a074c0520d4426b56f89bd8d1cf100faa31a22b47e77d73.webp",
        "fleming-quote.webp": "c02588a19f15269ea87fac9799d4f8bd32b3c83080f96e128d5cdde545f3c74e.webp",
        "gold-mgm.webp": "4a41530779bf9766507246ee401b279575d3bd6cad4275f036948482782d43df.webp",
        "silver-007.webp": "efdf621267434c5f4bc76d6f744d9acc662f06ac7cb665eed4cc41cda2e93556.webp"
    },
    "star-wars": {
        "field-compact.webp": "22cd065808d3e9ed482a3b3cdee00e3c202066bdf9911b7ce89b20b716f06ac9.webp",
        "field.webp": "49fb77acbac94192674c4cc8aa35474e008094904484fe8352f1adf8988603cf.webp",
        "formats.webp": "3e9c6d0a1a1b0d3640cb6424beed9f775f5a712341365d8f8032a2eb086d77e8.webp",
        "fox.webp": "ddc5c52a6be9219f3c6db4bce500028af21f116bf8de730ba726dff4cbe85522.webp",
        "lettering-compact.webp": "733386b37722b810b15a3c60b2dd2711443dd999fbbef261e6a10ff275b3d54c.webp",
        "lettering.webp": "6533e526dcfa1839b2a896177ec8c0eaadf8e2e167e1c29d63317785822b0b60.webp"
    },
    "star-trek": {
        "cbs-dvd.webp": "87c01afee3858d69d1255fac9b4693f7cc9b2de7db35dcc45f23a29d47c39077.webp",
        "cosmic-title.webp": "51174fed469572cc5b37ea2b6e911da28c94463b67733d2ae0f4ca99a5af219e.webp",
        "dvd-paramount.webp": "753cb1c4c9b1c66c0c21ba2f30e03c1c97424d35ce68da9a629b8ecb5555cf66.webp",
        "field.webp": "8b94e0763ff414e4c0fa3e383daf098a6958bb1e57e616daeedc57f6e0a1a2b6.webp",
        "field-compact.webp": "0b853d7e02d91bc57bad9f37d1fb943113c049effe760bc0e74889f5dd991fe4.webp"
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
