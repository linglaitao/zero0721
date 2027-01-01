"""Fetch and pin legally free real games used by simulator UI tests.

Games are placed only in ZeroPortTests resources (Debug simulator bundle). They are never
copied into the Release IPA by stage_ports.sh, and check_ipa.py rejects zip/game files.

Sources and licenses:
1. Zero After Midnight (original ONS adaptation of the project sample).
   Optional, local only: Narcissu Web Edition (Stage-nana Vol.24, English by insani and Haeleth).
   readme.txt: "You are allowed to redistribute this work to your heart's content
   so long as you do not modify its contents." Localization under PFSL.
   Archive sha256 is pinned; files inside narcissu_web_edition/ are copied unmodified.
2. The Question (Ren'Py official complete short visual novel, Ren'Py 8.5.3 tag).
   Ren'Py and demo artwork are MIT-licensed (see sphinx/source/license.rst, pinned).
   Each downloaded file is verified against its Git blob SHA-1 and size.
   Use the project contact sound instead of downloading the soundtrack.
3. KAG3 official feature-tour demo scenario (AetherKiri KAG3 demo, 5 languages including
   Simplified Chinese; KAG3 license permits modification and redistribution; Noto Sans
   CJK under SIL OFL). Files verified by Git blob SHA-1 and byte size.
"""
import hashlib
import json
import os
import concurrent.futures
from pathlib import Path, PurePosixPath
import sys
import tarfile
import time
import urllib.error
import urllib.request
import zipfile

ROOT = Path(__file__).resolve().parents[1]
OUT = ROOT / "build/test-games"
CACHE = ROOT / "build/test-game-cache"
STAMP_VERSION = "v4" + ("-local" if os.getenv("ZERO_NARCISSU") else "")

KAG_REV = "44ebced651f8d83e7e6de7eae3041582b52bf80f"
RP_REV = "8.5.3.26051504"
NARCISSU_SHA256 = "5a31facd97f62440e74e4d697aefb1e1f287e67498790b27c0a56ea6862bfd86"
NARCISSU_SIZE = 100683990

KAG_FILES = [
  {
    "path": "data/bgimage/_24.jpg",
    "sha": "2aeda619752901371411e1ef5f62ddb0c0623fa0",
    "size": 60434
  },
  {
    "path": "data/bgimage/_24_2.jpg",
    "sha": "ae52fac72b4a6f5d1b5cfca58bb9a86ebd8433ba",
    "size": 51834
  },
  {
    "path": "data/bgimage/_24_3.jpg",
    "sha": "d1542f1d3ab8e535c67ca702f52f7a68e16d54e0",
    "size": 40299
  },
  {
    "path": "data/bgimage/_24_4.jpg",
    "sha": "181d7871af05523557bde9de683909553df839ab",
    "size": 35788
  },
  {
    "path": "data/bgimage/_24_5.jpg",
    "sha": "d18227f727eb37c3a914fbb34763c13db43f4a6e",
    "size": 54788
  },
  {
    "path": "data/bgimage/～このファイルは削除してかまいません～.txt",
    "sha": "163770e2bf4a974f7de6d2bc187bc53061fce9e4",
    "size": 54
  },
  {
    "path": "data/bgm/～このファイルは削除してかまいません～.txt",
    "sha": "163770e2bf4a974f7de6d2bc187bc53061fce9e4",
    "size": 54
  },
  {
    "path": "data/fgimage/uni.jpg",
    "sha": "f0bb28f48ae15798e3114d4b9d68920327bc2172",
    "size": 39611
  },
  {
    "path": "data/fgimage/uni_m.jpg",
    "sha": "5002dca099c604f45fd5a9fe700c8aeffafdee04",
    "size": 23593
  },
  {
    "path": "data/fgimage/～このファイルは削除してかまいません～.txt",
    "sha": "163770e2bf4a974f7de6d2bc187bc53061fce9e4",
    "size": 54
  },
  {
    "path": "data/image/ExQuestion.png",
    "sha": "695582858d5550de6b9269bd4ec76a5c5c2bfd21",
    "size": 524
  },
  {
    "path": "data/image/messageframe.tlg",
    "sha": "6bb984361cd62bac45793e95bbec3f296ee5bbea",
    "size": 922
  },
  {
    "path": "data/image/snow_0.png",
    "sha": "ce015b770233bdefbe913972db20c99fa97735d6",
    "size": 124
  },
  {
    "path": "data/image/snow_1.png",
    "sha": "44d0dba45855899b68b40a8470682352cd08c907",
    "size": 158
  },
  {
    "path": "data/image/snow_2.png",
    "sha": "a6eb2e7b4aab46875e32c367a7fd8e07cee788eb",
    "size": 199
  },
  {
    "path": "data/image/snow_3.png",
    "sha": "4f52a7665e4f2fc13cf0dc54baaab9ca438d035f",
    "size": 239
  },
  {
    "path": "data/image/snow_4.png",
    "sha": "df2511ad15458f97f8adc64881770b40df60d467",
    "size": 281
  },
  {
    "path": "data/image/～このファイルは削除してかまいません～.txt",
    "sha": "163770e2bf4a974f7de6d2bc187bc53061fce9e4",
    "size": 54
  },
  {
    "path": "data/others/～このファイルは削除してかまいません～.txt",
    "sha": "163770e2bf4a974f7de6d2bc187bc53061fce9e4",
    "size": 54
  },
  {
    "path": "data/rule/nami.png",
    "sha": "b7dd4f7116925a6ec86a498d7e0d486792a98757",
    "size": 53494
  },
  {
    "path": "data/rule/trans1.png",
    "sha": "a486cfb4e985a598547908be1485c8df77638dd5",
    "size": 3128
  },
  {
    "path": "data/rule/～このファイルは削除してかまいません～.txt",
    "sha": "163770e2bf4a974f7de6d2bc187bc53061fce9e4",
    "size": 54
  },
  {
    "path": "data/scenario/first.ks",
    "sha": "6bbb72139bba2949c6cde8722fd15e26f1288299",
    "size": 28412
  },
  {
    "path": "data/scenario/first_ko.ks",
    "sha": "6bd94acc0297c708dc6485a2e951831f94d4c900",
    "size": 14252
  },
  {
    "path": "data/scenario/first_zh_cn.ks",
    "sha": "ed995765c228f6b39183ba7717cc3f4d62a1bbfd",
    "size": 12204
  },
  {
    "path": "data/scenario/first_zh_tw.ks",
    "sha": "98c07ff8408866fd8dd2ef96bbbf6fe5fb8e9450",
    "size": 12363
  },
  {
    "path": "data/scenario/snow.ks",
    "sha": "b5247618195d286d22f34376cc86d2c0ef3fd218",
    "size": 6510
  },
  {
    "path": "data/sound/～このファイルは削除してかまいません～.txt",
    "sha": "163770e2bf4a974f7de6d2bc187bc53061fce9e4",
    "size": 54
  },
  {
    "path": "data/startup.tjs",
    "sha": "0ab256771ba1bd74857d6801d2a1647fc494e90b",
    "size": 449
  },
  {
    "path": "data/system/AnimationLayer.tjs",
    "sha": "78d6ac6004da84601bbaa1b880e71c8a3a13d901",
    "size": 35654
  },
  {
    "path": "data/system/BGM.tjs",
    "sha": "c04635afc4e897d744b8a6bca760cecc604a2694",
    "size": 13600
  },
  {
    "path": "data/system/ButtonLayer.tjs",
    "sha": "2226f0d57a5df4230d8e30cca7bc0188783a7a3e",
    "size": 7826
  },
  {
    "path": "data/system/CheckBoxLayer.tjs",
    "sha": "43afa6ffa40d7800d4d255e571c601d1d5da7574",
    "size": 4864
  },
  {
    "path": "data/system/Conductor.tjs",
    "sha": "9e848ed864270c68d409a1bb019c67d873f4949f",
    "size": 12141
  },
  {
    "path": "data/system/Config.tjs",
    "sha": "b9740304c0ca8f271228b512fa7dc05387afdf41",
    "size": 30624
  },
  {
    "path": "data/system/DefaultMover.tjs",
    "sha": "ab4ce2547a3795c40250c4d861a420a1b793d2d0",
    "size": 7730
  },
  {
    "path": "data/system/EditLayer.tjs",
    "sha": "38f8abfdc7ec80fa68c26b123b51f239b455ab0a",
    "size": 16130
  },
  {
    "path": "data/system/GraphicLayer.tjs",
    "sha": "2c1842f3c0b71298f64418911c49958d20d81c2d",
    "size": 16064
  },
  {
    "path": "data/system/HistoryLayer.tjs",
    "sha": "b61d250e869ac92b93652c9d7f3182e64ba50d80",
    "size": 24461
  },
  {
    "path": "data/system/Initialize.tjs",
    "sha": "425389b45da9364fe129ed70ad52122ee88f7fd1",
    "size": 7903
  },
  {
    "path": "data/system/KAGLayer.tjs",
    "sha": "adf20f1e5271b47c7d94876e9af9d2026db454f1",
    "size": 14568
  },
  {
    "path": "data/system/LineBreak.asd",
    "sha": "1b1ea5379c072d1dd503b9469ade7bc8815cdcce",
    "size": 574
  },
  {
    "path": "data/system/LineBreak.png",
    "sha": "fa9dddd5bb45932b1ae621385c7944bfb7565263",
    "size": 81
  },
  {
    "path": "data/system/LineBreak_a.png",
    "sha": "020b6c42f23f2822bb2f0e91a5a4b16d4238390c",
    "size": 1972
  },
  {
    "path": "data/system/MainWindow.tjs",
    "sha": "652f874f37b4586f8d0dc9ea3e258214fc4afbcc",
    "size": 158849
  },
  {
    "path": "data/system/Menus.tjs",
    "sha": "c9287eae406af6d4ffbb3a55e04a316d10ceb389",
    "size": 8222
  },
  {
    "path": "data/system/MessageLayer.tjs",
    "sha": "b2c9cf2dceb005d6985363cdd4078f62a9572d12",
    "size": 79892
  },
  {
    "path": "data/system/Movie.tjs",
    "sha": "024753e4b49d2513c4b578f6b8e983a193812ef4",
    "size": 6968
  },
  {
    "path": "data/system/PageBreak.asd",
    "sha": "1b1ea5379c072d1dd503b9469ade7bc8815cdcce",
    "size": 574
  },
  {
    "path": "data/system/PageBreak.png",
    "sha": "fa9dddd5bb45932b1ae621385c7944bfb7565263",
    "size": 81
  },
  {
    "path": "data/system/PageBreak_a.png",
    "sha": "1b29dcdb1bae5a7c38b8b2e9967d50f116b4afd0",
    "size": 1768
  },
  {
    "path": "data/system/Plugin.tjs",
    "sha": "3d7b72de3be9269d0619a21357d50154c40aa4b3",
    "size": 3050
  },
  {
    "path": "data/system/SE.tjs",
    "sha": "fe8832d5c793936710a3e370d7dee30021feaaba",
    "size": 6523
  },
  {
    "path": "data/system/UpdateConfig.tjs",
    "sha": "4ae0958794516e25ef766f178f1a2c9c34dd8119",
    "size": 3162
  },
  {
    "path": "data/system/Utils.tjs",
    "sha": "6be36c5886a9ac01c501415918ae430517b99f18",
    "size": 3759
  },
  {
    "path": "data/system/YesNoDialog.tjs",
    "sha": "d7e1871ce86064c3123b631120bec7f10fd40f03",
    "size": 4443
  },
  {
    "path": "data/system/check.png",
    "sha": "e5902a30a23474769a0306efb6429b7ede5626dc",
    "size": 144
  },
  {
    "path": "data/system_polyfill/KAGParser.tjs",
    "sha": "4f73a516332fab0d898187ffff76e668574e1136",
    "size": 66736
  },
  {
    "path": "data/system_polyfill/MenuItem_stub.tjs",
    "sha": "57b93fa29d6d13a15bc617b3537fac8ac32bd7e8",
    "size": 421
  },
  {
    "path": "data/system_polyfill/NotoSansCJK-LICENSE.txt",
    "sha": "d952d62c065f3f35fb83a173496e90b21525aef3",
    "size": 4301
  },
  {
    "path": "data/system_polyfill/PolyfillInitialize.tjs",
    "sha": "652da230a08ff0aa35e670a1cbbbd33bb886c8cc",
    "size": 1637
  },
  {
    "path": "data/system_polyfill/font.ttf",
    "sha": "f56224957fb13a81b4c14bac34f2f058a017f9fb",
    "size": 16467736
  },
  {
    "path": "data/video/～このファイルは削除してかまいません～.txt",
    "sha": "163770e2bf4a974f7de6d2bc187bc53061fce9e4",
    "size": 54
  }
]
RP_FILES = [
  {
    "path": "game/gui.rpy",
    "sha": "bdac435ef56d53b7888993201393521445a6475b",
    "size": 15491
  },
  {
    "path": "game/gui/bar/bottom.png",
    "sha": "3822e64f7a134d84fca99bb8cf0c91d2999c96af",
    "size": 558
  },
  {
    "path": "game/gui/bar/left.png",
    "sha": "31cc09b6a34df29322f3475b28d3305ea1d96df7",
    "size": 382
  },
  {
    "path": "game/gui/bar/right.png",
    "sha": "2f02240b89e78ceb7d317681f10fcf0f0c9500f6",
    "size": 380
  },
  {
    "path": "game/gui/bar/top.png",
    "sha": "78a541d9105376649b7de984cfb4504b007cde92",
    "size": 558
  },
  {
    "path": "game/gui/button/check_foreground.png",
    "sha": "1f262e9887372f15a176ab0cdaeb23a33da00552",
    "size": 97
  },
  {
    "path": "game/gui/button/check_selected_foreground.png",
    "sha": "b285425f23bfc82738ef18dff9f8505b85802546",
    "size": 144
  },
  {
    "path": "game/gui/button/choice_hover_background.png",
    "sha": "3b955a4adf7b341a3e0549915e0f4ddf863c3181",
    "size": 917
  },
  {
    "path": "game/gui/button/choice_idle_background.png",
    "sha": "632758a9013596efa69679fda53e852381c2e8f2",
    "size": 841
  },
  {
    "path": "game/gui/button/hover_background.png",
    "sha": "98a69ecd6e78963c0a525e8e47c594bf1bb13b89",
    "size": 269
  },
  {
    "path": "game/gui/button/idle_background.png",
    "sha": "98a69ecd6e78963c0a525e8e47c594bf1bb13b89",
    "size": 269
  },
  {
    "path": "game/gui/button/quick_hover_background.png",
    "sha": "e98b76b064d39ee9e59da47f9bfe7d99ffaaf7b9",
    "size": 133
  },
  {
    "path": "game/gui/button/quick_idle_background.png",
    "sha": "e98b76b064d39ee9e59da47f9bfe7d99ffaaf7b9",
    "size": 133
  },
  {
    "path": "game/gui/button/radio_foreground.png",
    "sha": "1f262e9887372f15a176ab0cdaeb23a33da00552",
    "size": 97
  },
  {
    "path": "game/gui/button/radio_selected_foreground.png",
    "sha": "b285425f23bfc82738ef18dff9f8505b85802546",
    "size": 144
  },
  {
    "path": "game/gui/button/slot_hover_background.png",
    "sha": "f5cafd5286e610c5699ed58b77c917a77d7ab25d",
    "size": 1413
  },
  {
    "path": "game/gui/button/slot_idle_background.png",
    "sha": "b7238d6052d397f8fee142f3403584cf3f3e51c1",
    "size": 1540
  },
  {
    "path": "game/gui/frame.png",
    "sha": "329246b7df9d72028c58b3cc8b68a2ebef14bc03",
    "size": 3529
  },
  {
    "path": "game/gui/game_menu.png",
    "sha": "ae0b15bf4d52bfb80fb22f909ea1f3674741ee48",
    "size": 1817069
  },
  {
    "path": "game/gui/main_menu.png",
    "sha": "ae0b15bf4d52bfb80fb22f909ea1f3674741ee48",
    "size": 1817069
  },
  {
    "path": "game/gui/namebox.png",
    "sha": "98a69ecd6e78963c0a525e8e47c594bf1bb13b89",
    "size": 269
  },
  {
    "path": "game/gui/notify.png",
    "sha": "afdd0e373ac42a6051c9d2a2459dffb843a7a02b",
    "size": 950
  },
  {
    "path": "game/gui/nvl.png",
    "sha": "9bbe5d4f0e815d1104ab950266c421f1c40cdaad",
    "size": 18898
  },
  {
    "path": "game/gui/overlay/confirm.png",
    "sha": "5ab43e88dde42ae0d29490aa02a92c2881d8729c",
    "size": 17710
  },
  {
    "path": "game/gui/overlay/game_menu.png",
    "sha": "02376cf252408c36793d124215f8200e260a7fdb",
    "size": 18706
  },
  {
    "path": "game/gui/overlay/main_menu.png",
    "sha": "dd832ce7c804f7586ceb3bcc4b45e20f897c3541",
    "size": 18809
  },
  {
    "path": "game/gui/phone/nvl.png",
    "sha": "f6d4289fa7e325a4e54d7d0e3ed9dafdddc025ce",
    "size": 17710
  },
  {
    "path": "game/gui/phone/overlay/game_menu.png",
    "sha": "1ccd57f9fa6e115a996a3b800ad4528680954a25",
    "size": 18822
  },
  {
    "path": "game/gui/phone/overlay/main_menu.png",
    "sha": "df2ccf65be2fa2b17b47a064935dffcb943b2606",
    "size": 18629
  },
  {
    "path": "game/gui/phone/textbox.png",
    "sha": "ed7b0a622ad3932b4fdfe17728bdb7965e1d0551",
    "size": 5959
  },
  {
    "path": "game/gui/scrollbar/horizontal_hover_bar.png",
    "sha": "381ec65e22875d5f585959fbb1d395ca3a3fd617",
    "size": 260
  },
  {
    "path": "game/gui/scrollbar/horizontal_hover_thumb.png",
    "sha": "5ec1592fd40649e958ca5618d18d60765a2c2013",
    "size": 262
  },
  {
    "path": "game/gui/scrollbar/horizontal_idle_bar.png",
    "sha": "27547bc58127e70d4dd23acb132418b4090ecf75",
    "size": 261
  },
  {
    "path": "game/gui/scrollbar/horizontal_idle_thumb.png",
    "sha": "5e2e49de6b2873940c802a6454af2e4e5cec0e4a",
    "size": 260
  },
  {
    "path": "game/gui/scrollbar/vertical_hover_bar.png",
    "sha": "3d267adb8c15e36c648cd3bec1084b5d096b6fc4",
    "size": 383
  },
  {
    "path": "game/gui/scrollbar/vertical_hover_thumb.png",
    "sha": "171f9e88e0fcded4be1e6916fbecdbf1c128d48e",
    "size": 385
  },
  {
    "path": "game/gui/scrollbar/vertical_idle_bar.png",
    "sha": "3b0ba43e457fcc77bdb800a138b5d3ca6b4883a5",
    "size": 384
  },
  {
    "path": "game/gui/scrollbar/vertical_idle_thumb.png",
    "sha": "d2c14268179c1e68e13625ba472c2c71f582d003",
    "size": 383
  },
  {
    "path": "game/gui/skip.png",
    "sha": "734b21e7a5d5e821ece1c2bdc98b54db90217cc6",
    "size": 398
  },
  {
    "path": "game/gui/slider/horizontal_hover_bar.png",
    "sha": "f03af2d3d4dcffe203e4e5f0bedb869be5a1f5f4",
    "size": 331
  },
  {
    "path": "game/gui/slider/horizontal_hover_thumb.png",
    "sha": "68f30a22f3e71defec0d70d4958460f75eb345f9",
    "size": 106
  },
  {
    "path": "game/gui/slider/horizontal_idle_bar.png",
    "sha": "3a92271fa1acaa696a7b360734227670d68d49cb",
    "size": 332
  },
  {
    "path": "game/gui/slider/horizontal_idle_thumb.png",
    "sha": "a76aafa485daad59674525f78c81feef66d5c962",
    "size": 106
  },
  {
    "path": "game/gui/slider/vertical_hover_bar.png",
    "sha": "e64872f6b38791639dc29ef3cdc359bee1928951",
    "size": 422
  },
  {
    "path": "game/gui/slider/vertical_hover_thumb.png",
    "sha": "f406e2af35003844f7ed37ba8c209adbeb0e4988",
    "size": 103
  },
  {
    "path": "game/gui/slider/vertical_idle_bar.png",
    "sha": "5325e6fad7d71223c1e2b76ad7849e6b4a5c008a",
    "size": 423
  },
  {
    "path": "game/gui/slider/vertical_idle_thumb.png",
    "sha": "f5d1d9763c8b98274eb8b66ef280ea2f4fa70b75",
    "size": 103
  },
  {
    "path": "game/gui/textbox.png",
    "sha": "618bcb8b13fbdbbe883bd14e78bcc43d84344686",
    "size": 4944
  },
  {
    "path": "game/gui/window_icon.png",
    "sha": "a2b6d58264becee4c201786cf9f03f29b4e47d5e",
    "size": 24527
  },
  {
    "path": "game/images/bg club.jpg",
    "sha": "f20ba407066644e22a4b657a7d0cd6963aeb9aae",
    "size": 984435
  },
  {
    "path": "game/images/bg lecturehall.jpg",
    "sha": "6b1e941df8fc83b7126da44b148db1c0b1038659",
    "size": 125015
  },
  {
    "path": "game/images/bg meadow.jpg",
    "sha": "382b78af2e56df17fa096a48d0e01fb5ad7b737c",
    "size": 733434
  },
  {
    "path": "game/images/bg uni.jpg",
    "sha": "603b2e360bc1967b45849056db693110639d60a3",
    "size": 445192
  },
  {
    "path": "game/images/sylvie blue giggle.png",
    "sha": "e7b5e811999101c33d53341d7a2f328c7bd25cd4",
    "size": 228229
  },
  {
    "path": "game/images/sylvie blue normal.png",
    "sha": "ae6d0e6dd976c3089dd6196a602507720c2a160b",
    "size": 228982
  },
  {
    "path": "game/images/sylvie blue smile.png",
    "sha": "daa950ae11cc88c23f41ad7eb48d7c1c136d5d12",
    "size": 229629
  },
  {
    "path": "game/images/sylvie blue surprised.png",
    "sha": "ab89dc35499f511fd965a9e4f22348535f24d0f2",
    "size": 228428
  },
  {
    "path": "game/images/sylvie green giggle.png",
    "sha": "fcc3b8e8bba48150ee8efb3c6bac32e8427956a5",
    "size": 264896
  },
  {
    "path": "game/images/sylvie green normal.png",
    "sha": "ebdf14e7c6741da6cac53691f2520238445a3021",
    "size": 265734
  },
  {
    "path": "game/images/sylvie green smile.png",
    "sha": "3b61d5510e98c5201c8693126e17a6fcb5d4eaaf",
    "size": 266526
  },
  {
    "path": "game/images/sylvie green surprised.png",
    "sha": "15e4a938561535c666d0a80c9cc739095aafb3cb",
    "size": 265591
  },
  {
    "path": "game/options.rpy",
    "sha": "6816dc59eac201af8e8db245e70e51f901a7ba70",
    "size": 6876
  },
  {
    "path": "game/screens.rpy",
    "sha": "aeb6173fceeed4004c5e07eb44632aabe6cc2b92",
    "size": 40016
  },
  {
    "path": "game/script.rpy",
    "sha": "ec1766da8e202ff4194812560519aa80228dabb2",
    "size": 6150
  },
  {
    "path": "game/testcases.rpy",
    "sha": "92a53ffae19e24102c41ed2b97f89fa64afbde0d",
    "size": 994
  }
]
RP_LICENSE = {
  "path": "RenPy-LICENSE.rst",
  "repo_path": "sphinx/source/license.rst",
  "sha": "5c4f9a3777db920853d3bc11abeb04de9e284a63",
  "size": 101413
}


def fetch(url, cache_name):
    CACHE.mkdir(parents=True, exist_ok=True)
    target = CACHE / cache_name
    if target.exists() and target.stat().st_size > 0:
        return target
    last = None
    for attempt in range(1, 5):
        try:
            req = urllib.request.Request(url, headers={"User-Agent": "zero0721-test-games/1.0"})
            with urllib.request.urlopen(req, timeout=180) as r, target.open("wb") as out:
                while True:
                    chunk = r.read(1 << 20)
                    if not chunk:
                        break
                    out.write(chunk)
            return target
        except (urllib.error.URLError, OSError, TimeoutError) as exc:
            last = exc
            target.unlink(missing_ok=True)
            print(f"download retry {attempt} {url}: {exc}", flush=True)
            time.sleep(attempt * 5)
    raise RuntimeError(f"download failed: {url}: {last}")


def fetch_blob(base_url, repo_path, sha, size):
    path = fetch(f"{base_url}{urllib.request.quote(repo_path)}", "blob-" + sha)
    data = path.read_bytes()
    digest = hashlib.sha1(f"blob {len(data)}\0".encode() + data).hexdigest()
    if len(data) != size or digest != sha:
        raise SystemExit(f"Blob mismatch for {repo_path}: size={len(data)} sha1={digest}")
    return data


def write_zip(dest, entries):
    temporary = dest.with_suffix(".tmp")
    with zipfile.ZipFile(temporary, "w", compression=zipfile.ZIP_STORED) as z:
        for name in sorted(entries):
            info = zipfile.ZipInfo(name, date_time=(1980, 1, 1, 0, 0, 0))
            info.compress_type = zipfile.ZIP_STORED
            info.external_attr = 0o644 << 16
            z.writestr(info, entries[name])
    temporary.replace(dest)
    print(f"Wrote {dest.name}: {len(entries)} files, {dest.stat().st_size} bytes", flush=True)


def game_files(base, items):
    # Two upstream names can share one object. Fetch each object only once.
    unique = {item["sha"]: item for item in items}
    def download(item):
        return fetch_blob(base, item["path"], item["sha"], item["size"])
    with concurrent.futures.ThreadPoolExecutor(max_workers=6) as pool:
        blobs = dict(zip(unique, pool.map(download, unique.values())))
    return {item["path"]: blobs[item["sha"]] for item in items}


def local_assets():
    with zipfile.ZipFile(ROOT / "Catalog/midnight.zip") as z:
        return {p: z.read(p) for p in ("bg/dawn.jpg", "bg/night.jpg", "se/contact.ogg", "font/OFL.txt")}


def build_ons():
    entries = local_assets()
    entries["0.txt"] = (ROOT / "tools/test-games/after-midnight.txt").read_bytes()
    entries["game.json"] = json.dumps({
        "title": "Zero After Midnight",
        "studio": "Zero0721",
        "summary": "A two-ending observatory story for ONScripterYuri.",
        "cover": "bg/night.jpg",
    }).encode()
    write_zip(OUT / "ONS.zip", entries)


def build_narcissu():
    archive = Path(os.environ["ZERO_NARCISSU"])
    data = archive.read_bytes()
    digest = hashlib.sha256(data).hexdigest()
    if len(data) != NARCISSU_SIZE or digest != NARCISSU_SHA256:
        raise SystemExit(f"Narcissu archive mismatch: size={len(data)} sha256={digest}")
    entries = {}
    with tarfile.open(archive, "r:bz2") as tar:
        for member in tar.getmembers():
            prefix = "narcissu_web_edition/"
            if not member.isfile() or not member.name.startswith(prefix):
                continue
            rel = member.name[len(prefix):]
            if not rel or ".." in PurePosixPath(rel).parts:
                continue
            stream = tar.extractfile(member)
            if stream is None:
                raise SystemExit("Missing member stream: " + member.name)
            entries[rel] = stream.read()
    if "nscript.dat" not in entries or "arc.nsa" not in entries:
        raise SystemExit("Narcissu archive lacks nscript.dat/arc.nsa")
    entries["game.json"] = json.dumps({
        "title": "Narcissu Web Edition",
        "studio": "Stage-nana (insani + Haeleth)",
        "summary": "Official free Web Edition, English localization (PFSL).",
        "version": "Web Edition",
    }, ensure_ascii=False).encode("utf-8")
    write_zip(OUT / "Narcissu.zip", entries)


def build_renpy():
    base = f"https://raw.githubusercontent.com/renpy/renpy/{RP_REV}/"
    entries = game_files(base + "the_question/", RP_FILES)
    entries["game/contact.ogg"] = local_assets()["se/contact.ogg"]
    script = entries["game/script.rpy"]
    assert script.count(b'play music "illurock.opus"') == 1 and b'label rightaway:' in script
    entries["game/script.rpy"] = script.replace(
        b'play music "illurock.opus"', b'play sound "contact.ogg" loop'
    ).replace(b'label rightaway:', b'label rightaway:\n    $ zero_evidence("branch", "rightaway")')
    entries["game/zero_test.rpy"] = (ROOT / "tools/test-games/trace.rpy").read_bytes()
    entries["RenPy-LICENSE.rst"] = fetch_blob(base, RP_LICENSE["repo_path"], RP_LICENSE["sha"], RP_LICENSE["size"])
    entries["game/game.json"] = json.dumps({
        "title": "The Question",
        "studio": "Ren'Py (PyTom / renpy team, MIT)",
        "summary": "Official Ren'Py complete short visual novel with branching endings.",
        "version": "8.5.3",
        "cover": "gui/main_menu.png",
    }, ensure_ascii=False).encode("utf-8")
    write_zip(OUT / "RenPy.zip", entries)


def build_kiri():
    base = f"https://raw.githubusercontent.com/AetherKiri/Aether/{KAG_REV}/"
    entries = game_files(base + "demos/aetherkiri-kag3/", KAG_FILES)
    entries["data/sound/contact.ogg"] = local_assets()["se/contact.ogg"]
    first = entries["data/scenario/first.ks"]
    assert b"@wait time=200" in first
    entries["data/scenario/first.ks"] = first.replace(
        b"@wait time=200", b'@wait time=200\n@playse storage="contact.ogg"', 1)
    entries["data/game.json"] = json.dumps({
        "title": "KAG3 Demo",
        "studio": "KAG3 official tour (KAG3 license, OFL font)",
        "summary": "KAG3 feature-tour demo scenario with 5 languages, branches and full KAG3 system.",
        "cover": "bgimage/_24.jpg",
    }, ensure_ascii=False).encode("utf-8")
    write_zip(OUT / "KiriKiri.zip", entries)


def main():
    OUT.mkdir(parents=True, exist_ok=True)
    stamp = OUT / ".version"
    inputs = [Path(__file__), ROOT / "tools/test-games/trace.rpy",
              ROOT / "tools/test-games/after-midnight.txt", ROOT / "Catalog/midnight.zip"]
    version = STAMP_VERSION + "-" + hashlib.sha256(b"".join(p.read_bytes() for p in inputs)).hexdigest()
    expected = {"KiriKiri.zip", "ONS.zip", "RenPy.zip"}
    if os.getenv("ZERO_NARCISSU"):
        expected.add("Narcissu.zip")
    elif (OUT / "Narcissu.zip").exists():
        (OUT / "Narcissu.zip").unlink()
    if stamp.exists() and stamp.read_text() == version and all((OUT / n).is_file() for n in expected):
        print("Test game archives already prepared", flush=True)
        return
    build_renpy()
    build_kiri()
    build_ons()
    if os.getenv("ZERO_NARCISSU"):
        build_narcissu()
    manifest = {name: hashlib.sha256((OUT / name).read_bytes()).hexdigest() for name in sorted(expected)}
    (OUT / "MANIFEST.json").write_text(json.dumps(manifest, indent=2) + "\n", encoding="utf-8")
    # Keep only the three archives and manifest in OUT so XcodeGen bundles nothing else.
    for extra in OUT.iterdir():
        if extra.name not in expected | {"MANIFEST.json", ".version"}:
            raise SystemExit(f"Unexpected file in test-games directory: {extra}")
    stamp.write_text(version)


if __name__ == "__main__":
    sys.exit(main())
