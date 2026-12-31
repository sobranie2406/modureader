// Keep the original files pinned. Local names must not collide with the
// bundled subset, which is also called SourceHanSerifSC-Regular.otf.
const _serif =
    'adobe-fonts/source-han-serif/7889f11bf31170b5d092a083b357c8c8130f89e0';
const _sans =
    'adobe-fonts/source-han-sans/a4f7cf94edfb9d7ffbdfc4841de276358bd7e0f2';
const _wenkai = 'lxgw/LxgwWenKai/b3c80faad2a95745a1733ca96efabf3c169b3746';
const _literata =
    'google/fonts/d50d12f162efc7bde4ce60f64b03949c56c9f317/ofl/literata';

const openFonts = {
  'Modu-SourceHanSerifSC-Regular.otf': (
    zh: '思源宋体 · 简体常规（完整版）',
    en: 'Source Han Serif SC Regular (Full)',
    official: 'https://github.com/adobe-fonts/source-han-serif',
    path: '$_serif/OTF/SimplifiedChinese/SourceHanSerifSC-Regular.otf',
    license: '$_serif/LICENSE.txt',
    size: 24543332,
    sha256: '78aa7a328fd974df2d688c8a9fd74a33d8334dfa84ab24d9d11efb2ffc464117',
  ),
  'Modu-SourceHanSerifSC-Bold.otf': (
    zh: '思源宋体 · 简体粗体（完整版）',
    en: 'Source Han Serif SC Bold (Full)',
    official: 'https://github.com/adobe-fonts/source-han-serif',
    path: '$_serif/OTF/SimplifiedChinese/SourceHanSerifSC-Bold.otf',
    license: '$_serif/LICENSE.txt',
    size: 25521732,
    sha256: '706b8c0de2deff6cbc0c87e2cdedfd33a78b7ffd76cebb4549012f197ba611fe',
  ),
  'Modu-SourceHanSerifTC-Regular.otf': (
    zh: '思源宋體 · 繁體常規（完整版）',
    en: 'Source Han Serif TC Regular (Full)',
    official: 'https://github.com/adobe-fonts/source-han-serif',
    path: '$_serif/OTF/TraditionalChinese/SourceHanSerifTC-Regular.otf',
    license: '$_serif/LICENSE.txt',
    size: 24542148,
    sha256: '659c9606d8fda03372247b99ec5e5bbc5a034e06a70d80fb00546772c582d3e5',
  ),
  'Modu-SourceHanSansSC-Regular.otf': (
    zh: '思源黑体 · 简体常规',
    en: 'Source Han Sans SC Regular',
    official: 'https://github.com/adobe-fonts/source-han-sans',
    path: '$_sans/OTF/SimplifiedChinese/SourceHanSansSC-Regular.otf',
    license: '$_sans/LICENSE.txt',
    size: 16529832,
    sha256: 'f1d8611151880c6c336aabeac4640ef434fa13cbfbf1ffe82d0a71b2a5637256',
  ),
  'Modu-LXGWWenKai-Regular.ttf': (
    zh: '霞鹜文楷 · 常规',
    en: 'LXGW WenKai Regular',
    official: 'https://github.com/lxgw/LxgwWenKai',
    path: '$_wenkai/fonts/TTF/LXGWWenKai-Regular.ttf',
    license: '$_wenkai/OFL.txt',
    size: 25937144,
    sha256: '9fe0868ce1910bfab748506c4d01015f257a1bcbc4ef08658b1744a6548ddc90',
  ),
  'Modu-Literata.ttf': (
    zh: 'Literata · 西文衬线体',
    en: 'Literata (Latin serif)',
    official: 'https://fonts.google.com/specimen/Literata',
    path: '$_literata/Literata%5Bopsz,wght%5D.ttf',
    license: '$_literata/OFL.txt',
    size: 955132,
    sha256: 'b41138c9373112f32abb589cc22e8674b06ed4048b0c513be922bdd26f274440',
  ),
};
