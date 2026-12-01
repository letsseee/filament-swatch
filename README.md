# Filament Swatch for PrusaSlicer 3

A PrusaSlicer 3 plugin that adds a small printable swatch card for the selected filament to the bed.
Print one per spool and keep them on a keyring, so you remember what each filament looks like and
how to print it.

The card has:

- the filament's name in raised text, for example *Prusament PLA*;
- an optional second line, for example the colour (*Galaxy Black*);
- the nozzle and bed temperatures from the filament preset;
- a strip of steps 0.2, 0.4, 0.6, 0.8 and 1.0 mm thick (thinnest on the left), which shows how
  see-through the filament is;
- a 5 mm keyring hole in the top left corner.

## Use

1. Pick the filament in PrusaSlicer.
2. **Menu → Plugins → Filament → Swatch card**.
3. Change any settings you like and click OK. The card appears on the bed.
4. Slice and print. Print it with layers of 0.2 mm or less, so the thinnest step comes out.

## Settings

| Setting | Default | What it does |
|---|---|---|
| Name on the card | blank | Leave blank to use the filament's brand and material, for example *Prusament PLA*. Type a name to use that instead, for example *Prusament PC Blend*. |
| Second line | blank | An extra line under the name, for example the colour. |
| Card width (mm) | 75 | 50 to 150. |
| Card height (mm) | 40 | 25 to 80. |
| Name text height (mm) | 6 | The other lines are a bit smaller. |
| Keyring hole | on | Untick for a card with no hole. |

A long name goes onto two lines, and any line that doesn't fit gets smaller until it does.
Numbers outside the ranges above are moved into them.

Plugins can't read the name of the filament preset, only its settings, so the card's name is
made from the brand and material settings. For a preset such as *Prusament PC Blend* that gives
*Prusament PC*. Type the full name in **Name on the card** when you want it. PrusaSlicer's filament
presets don't include the colour either, so type it on the second line.
If something goes wrong, the plugin puts a plate on the bed with the message in raised text,
because PrusaSlicer doesn't show plugin errors.

The card uses the first filament (the first extruder on a multi-tool printer).

## Install

In PrusaSlicer 3: **Menu → Plugins → Plugin Marketplace**, search for *Filament Swatch*, and install.

## Releasing a new version

1. Edit the files in `plugin/` and raise `version` in `plugin/manifest.json`.
2. Publish a GitHub release tagged `v<version>` (for example `v1.0.1`).
   The workflow in `.github/workflows/release.yml` signs the plugin and uploads it to the marketplace.
