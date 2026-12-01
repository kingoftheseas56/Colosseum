# Universe library: 3D realism test (throwaway reference)

This folder is the reference for `docs/plans/2026-12-01-universe-library-shelf-design.md`. It is a still-image spike, not product code. Hemanth looked at its renders and approved the look on 2026-12-01 ("that is a masterpiece").

- `shelf2.template.qml`: the Qt Quick 3D scene. `__NAME__` placeholders are filled in by `render.py`.
- `render.py`: fills the placeholders, runs `qml.exe` in an invisible, click-through window, and grabs `wide.png` and `close.png`. Its paths point at the author's scratch folder; treat it as a record of the settings, not as a tool.
- `pack.py`: the compartment packing rules, plus trimming for banner-style covers. Run as `python -I pack.py pj_groups.json out.json 103 --gap=3 --pad=3.5`.
- `bands_*.json`: packed layouts for Middle-earth and for Percy Jackson at true size.
- `renders/`: the approved look.
  - `01` and `02` use the final wood ("darker still") and the final lettering.
  - `03` to `05` are earlier passes with lighter wood.

## Final settings (approved)

| Group | Values |
|---|---|
| Wood | Poly Haven `european_walnut_veneer_05` 2K (diffuse, rough, nor_gl; CC0), 90 cm per tile. Frame tint `#946e52`, back-board tint `#7a5a43`. Material roughness ×0.55, normal 0.5, clearcoat 0.2. |
| Lamps | `#ffcb92`, brightness 6.5, quadratic fade 0.6, cone 95° (inner 25°), tilted 58° down and back, one per ~60 cm of compartment. Emissive lamp line `1.5, 0.78, 0.26`. |
| Room | Directional fill 0.06 and a warm point key 2.2 from the upper left. ACES tone map, exposure 0.9, saturation 1.12, contrast 1.06, SSAO 100. No glow: it put halos on the gold cover print. |
| Covers | Roughness 0.62, specular 0.22. Books lean back 8°, 3.4 cm thick, with a soft contact shadow. |
| Geometry (cm) | Book height 23, width from cover aspect. Gap 3, compartment padding 3.5, upright 3, cheek 5, rail 5.2, inner shelf 1.8, headroom 12, depth 30. |
| Lettering | Cinzel (bundled, OFL), weight Black, gilt `#ffd98a`, emissive `0.95, 0.78, 0.42`, dark engraved shadow `#d0150a03`, on the rail front above each category. |
