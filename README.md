# Saint Javelin Tools

Guild companion addon for **World of Warcraft: Forever** (1.60.1, Interface 16001), made for the Saint Javelin guild.

- Guild roster with main and second specs
- Guild chat history kept between sessions, copy mode
- Events with an in-addon calendar and raid signups by role and spec
- Guild recipe book: BiS items, enchants, potions, flasks, reagents, auction house search
- Guildmates on the world map

The addon interface is in Ukrainian; game data is in English.

## Install
Through the CurseForge app (game version WoW Forever), or unpack the release zip into
`World of Warcraft\_forever_\Interface\AddOns`.

## Releasing a new version
1. Add a heading with the new version at the top of `CHANGELOG.md`, for example `## 0.6.4`, with the changes under it.
2. Push to `main`.
3. GitHub Actions sees a version without a tag, tags the commit, packages the addon and uploads it
   to CurseForge and GitHub Releases. Pushes that keep the same version do not release anything.

Requires the repository secret `CF_API_KEY` (a CurseForge API token) and
`## X-Curse-Project-ID` in `SaintJavelinTools.toc`.
