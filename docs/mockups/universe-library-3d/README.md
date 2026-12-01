# Universe library: 3D realism test (throwaway reference)

This folder is the reference for `docs/plans/2026-12-01-universe-library-shelf-design.md`. It is a still-image spike, not product code. Hemanth looked at its renders and approved the look on 2026-12-01 ("that is a masterpiece").

- `shelf2.template.qml`: the Qt Quick 3D scene. `__NAME__` placeholders are filled in by `render.py`.
- `render.py`: fills the placeholders, runs `qml.exe` in an invisible, click-through window, and grabs `wide.png` and `close.png`. Its paths point at the author's scratch folder; treat it as a record of the settings, not as a tool.
- `pack.py`: the compartment packing rules, plus trimming for banner-style covers. Run as `python -I pack.py pj_groups.json out.json 103 --gap=3 --pad=3.5`.
- `bands_*.json`: packed layouts for Middle-earth and for Percy Jackson at true size.
- `renders/`: the approved look.
  - **`07` is the final look: wood, plus category names on paper labels.** `06` is the same wood with bare gilt lettering.
  - `01` and `02` show the true-size layout with an earlier, too-dark wood ("darker still" dimmed the whole scene; Hemanth rejected that).
  - `03` to `05` are earlier passes with lighter wood.

## Final settings (approved)

| Group | Values |
|---|---|
| Wood | Poly Haven `black_walnut_veneer_02` 2K (diffuse, rough, nor_gl; CC0), 90 cm per tile. Frame tint `#f7f2ff`, back-board tint `#dcd8e2`, matched by measurement to Hemanth's rosewood-door photo. Material roughness ×0.55, normal 0.5, clearcoat 0.6 (clearcoat roughness 0.16), light probe 0.45. |
| Lamps | `#ffdcb8`, brightness 6.5, quadratic fade 0.6, cone 95° (inner 25°), tilted 58° down and back, one per ~60 cm of compartment. Emissive lamp line `1.5, 0.78, 0.26`. |
| Room | Directional fill 0.14 (`#fff4ea`) and a point key 2.6 (`#fff0e0`) from the upper left. ACES tone map, exposure 0.92, saturation 1.05, contrast 1.06, SSAO 100. No glow: it put halos on the gold cover print. |
| Covers | Roughness 0.62, specular 0.22. Books lean back 8°, 3.4 cm thick, with a soft contact shadow. |
| Geometry (cm) | Book height 23, width from cover aspect. Gap 3, compartment padding 3.5, upright 3, cheek 5, rail 5.2, inner shelf 1.8, headroom 12, depth 30. |
| Labels | Aged-paper label behind each name, painted with the dock World Map parchment recipe (`DockWorldMapMaterial.qml`): gradient `#f4dfae` to `#d8b276`, mottling, fibre veins, darker aged edges, soft drop shadow. Height 0.78 of the rail, name plus about one rail-height of padding wide. Ink `#2a1709`, Domitian Bold (OFL, CTAN) in small capitals, size 0.58 and letter spacing 0.05 of the rail height. Render `08` is the final label font; `07` used Cinzel, which was rejected. `09` and `10` are the font lineups. |
| Lettering | **2D text over the 3D view**, placed by projecting each rail with `View3D.mapFrom3DScene`. Cinzel (bundled, OFL), weight Black, gold `#f0c35a`, with a dark copy (`#e0140a03`) offset 2.5% right and 4% down of the label height as the engraved edge. In-scene 3D lettering went olive under the tone curve. |
