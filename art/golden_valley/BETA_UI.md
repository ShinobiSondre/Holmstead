# Golden Valley beta skin: visual refresh

Turn on the existing **Detailed skin (Beta)** option to see the Golden Harbor
painted look. No new setting, controls, panels, layout changes, or game rules.
Turning it off restores the prior home/lobby art, card and dice rendering,
button trim, tile shadows and the original coast. The existing tile-motion
option can freeze the surf. The board and the transparent toolbar retain
their existing geometry and transparency.

Changes: painted harbor/tavern backdrops, subtle brass trim on existing
controls, original painted resource faces, matching development/progress
frames and backs, ivory dice with the current animated pips, painted coastline
only on exposed non-fog land edges, and a subtle contact shadow on painted
terrain. Development/progress iconography, translations, colors and all hit
targets remain driven by game code; fish art is included as a companion asset.

Runtime files are registered in `pubspec.yaml` under
`assets/golden_valley_beta/`. `shore.png` is a 4×4 row-major sheet with 16
1024×128 frames, using the Golden Valley water overview as the art reference.
Asset dimensions and source hashes for the deliverables are in `manifest.json`.
