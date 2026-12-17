# Third-party notices

Ridu Station's own source code is licensed under GPLv3. This file credits the software, data, artwork and fonts it builds on, with each one's terms.

## Software references

- **genshin.py** informed the Swift HoYoLAB request handling, response codes, and game data mappings. Copyright (c) 2021 sadru. [Source and MIT license](https://github.com/seriaati/genshin.py/blob/master/LICENSE)
- **HoYo.Gacha** informed the Swift Signal Search importer's handling of HoYo gacha log response codes. Copyright (c) 2022 - Present The lgou2w <lgou2w@hotmail.com>. The upstream project offers MIT or Apache-2.0. This notice uses the MIT option. [Source and MIT license](https://github.com/lgou2w/HoYo.Gacha/blob/main/LICENSE-MIT)

### MIT license

Permission is hereby granted, free of charge, to any person obtaining a copy
of this software and associated documentation files (the "Software"), to deal
in the Software without restriction, including without limitation the rights
to use, copy, modify, merge, publish, distribute, sublicense, and/or sell
copies of the Software, and to permit persons to whom the Software is
furnished to do so, subject to the following conditions:

The above copyright notice and this permission notice shall be included in all
copies or substantial portions of the Software.

THE SOFTWARE IS PROVIDED "AS IS", WITHOUT WARRANTY OF ANY KIND, EXPRESS OR
IMPLIED, INCLUDING BUT NOT LIMITED TO THE WARRANTIES OF MERCHANTABILITY,
FITNESS FOR A PARTICULAR PURPOSE AND NONINFRINGEMENT. IN NO EVENT SHALL THE
AUTHORS OR COPYRIGHT HOLDERS BE LIABLE FOR ANY CLAIM, DAMAGES OR OTHER
LIABILITY, WHETHER IN AN ACTION OF CONTRACT, TORT OR OTHERWISE, ARISING FROM,
OUT OF OR IN CONNECTION WITH THE SOFTWARE OR THE USE OR OTHER DEALINGS IN THE
SOFTWARE.

## Data and content

- **Enka.Network** provides public showcases and serves game artwork. Ridu Station bundles tables from `seriaati/enka-py-assets` for names, items, and stat calculations, and refreshes them along with Enka.Network's published tables. Neither table repository declares a license. [Enka.Network](https://enka.network/) · [Enka tables](https://github.com/EnkaNetwork/API-docs/tree/master/store/zzz) · [Table source](https://github.com/seriaati/enka-py-assets/tree/main/data/zzz)
- **Zenless Zone Zero Wiki contributors** provide references, data and artwork for banners, redemption codes, the Codex and widget backgrounds. Ridu Station parses and reformats wiki tables and text, and fetches images at runtime. The wiki's community text is available under CC BY-SA 3.0 unless otherwise noted. The same license applies to adaptations of that text. Game artwork and other media can have separate rights. [Wiki](https://zenless-zone-zero.fandom.com/wiki/Zenless_Zone_Zero_Wiki) · [Banner history](https://zenless-zone-zero.fandom.com/wiki/Signal_Search/History) · [Redemption codes](https://zenless-zone-zero.fandom.com/wiki/Redemption_Code) · [CC BY-SA 3.0](https://creativecommons.org/licenses/by-sa/3.0/)
- **HoYoWiki** provides attribute and specialty icons, Bangboo portraits and W-Engine animations. Ridu Station fetches them at runtime and caches them on the device. [HoYoWiki](https://wiki.hoyolab.com/)
- **StarRailAssistant** publishes the event feed. Ridu Station fetches the feed and bundles an offline snapshot. [Feed source](https://starrailassistant.top/api/v1/activity/zzz-en-US.json)

Zenless Zone Zero artwork belongs to HoYoverse and its respective owners and remains subject to their terms. Ridu Station sells only its own finishes, never game artwork.

## Fonts

**Tektur** is copyright 2023 The Tektur Project Authors and available under the SIL Open Font License 1.1. Ridu Station bundles the font with its license. [Tektur project](https://github.com/hyvyys/Tektur) · [Bundled license](Packages/StationDesignKit/Sources/StationDesignKit/Tektur/OFL.txt)

The drawings in `docs/assets` are original. Their lettering is outlined from Tektur and **Inter**, copyright 2020 The Inter Project Authors, also under the SIL Open Font License 1.1. [Inter project](https://github.com/rsms/inter)
