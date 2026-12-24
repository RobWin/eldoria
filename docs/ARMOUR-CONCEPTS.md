# Armour and helmet concepts (humans)

**Concept, not part of the kit.** Nothing here is exported, in a manifest or checked by the kit's gates. The sheets
exist so that the owner can choose; a chosen design is then rebuilt as kit pieces with its own budget and checks.

Source: `tools/gen/characters/human_concepts.py`. It imports the kit modules read-only and builds a slimmer body in
its own process only. Render everything (or part of it with `-- --only helmets,details,styles,wear,compare,pose`):

```
blender --background --factory-startup --disable-autoexec --python-exit-code 1 --python tools/gen/characters/human_concepts.py
```

The images go to `assets/previews/armour-concepts/`, which Git ignores. No image is stored in Git.

## Helmets

| No. | Name | Idea | Triangles |
|---|---|---|---:|
| 1 | Kronenhelm | Great helm, brass cross with slits, ring of leaf points, blue cloth at the back | 7084 |
| 2 | Schnabelhelm | Pointed fluted skull, beak visor with breathing holes, mail collar | 13172 |
| 3 | Schweifhelm | Long flaring tail, keeled bevor, engraved band, three feathers | 12520 |
| 4 | Rossschweif-Helm | T-shaped face opening, hanging red horsehair tail | 6424 |
| 5 | Schwingenhelm | Open face, layered plate wings swept back | 8556 |
| 6 | Dornenhelm | Dark, narrow glowing slit, fan of blades, horns thrown forward | 5824 |
| 7 | Hoplitenhelm | Bronze, almond eyes, tall lengthwise crest | 7344 |
| 8 | Offiziershelm | Crosswise red and cream crest, cheek guards, neck guard | 7828 |
| 9 | Alter Eisenhut | Dented kettle hat, bitten brim, mail, leather strap, arrow stuck in it | 9832 |
| 10 | Kriegsherr (Boss) | Gold face mask with plate beard, broken crown, tall horns | 8600 |

## Armour styles

Triangles are armour and cloth without the body; the total includes the helmet named.

| Style | Name | Idea | Helmet | Without helmet | Total |
|---|---|---|---:|---:|---:|
| A | Königsgarde | Steel and brass, blue tabard, short cape | 5 | 43164 | 51720 |
| B | Alter Söldner | Quilt, rusty breastplate, one steel and one leather shoulder, unequal legs | 9 | 34568 | 44400 |
| C | Kriegsherr (Boss) | Heavy dark iron, spikes, fur, torn red cape; heavy on purpose (the owner allows one or two heavy bosses) | 10 | 44684 | 53284 |
| D | Bronzekrieger | Muscled cuirass, leather strips, greaves, red cape | 7 | 36484 | 43828 |

Helmets 5 and 7 have since been rebuilt as kit pieces (`CHARACTER-VARIANTS.md`, "Looks").

These counts are far above the kit's budgets (`human_armour.py`: helmet 3000, whole set 16500). A chosen design has to
be reduced: mail, trims and plumes cost the most.

Wear is shown on style A as new, used and battered: duller metal, rust and tarnish towards edges and lower parts,
dents, notched rims, torn cloth, a leather shoulder in place of the lost one and a missing knee plate. The wear sheets
cut the faces much finer than the counts above; in the game this would need another method, for example textures.

## Sheets

`01` all helmets, `02` to `04` helmets from four sides, `05` all styles, `06` to `09` one style each from four sides,
`10` and `11` wear, `12` current armour beside the new slim fit, `13` raised arm and stride.

## References

The image searches were made by the coordinating session, which only viewed the result pages; no reference image was
downloaded or copied, and the author of the models opened none. Searches (2026-12-24):

- https://duckduckgo.com/?q=fantasy+knight+helmet+design+concept+art+sallet+winged+crest&iax=images&ia=images
- https://duckduckgo.com/?q=battle+worn+rusty+knight+armor+slim+greek+roman+helmet+fantasy+concept&iax=images&ia=images
- text research on historical helmet types: https://www.thecollector.com/medieval-helmet-types,
  https://www.metmuseum.org/toah/hd/arms/hd_arms.htm, https://en.wikipedia.org/wiki/Salade,
  https://en.wikipedia.org/wiki/Imperial_helmet

Only these abstract traits were taken from the written summary: tall lengthwise or crosswise plumes in red or blue;
wings sweeping back; beak or wedge visors with slits and rows of holes; cheek plates that extend the line of the face;
layered neck plates; dark weathered iron with brown rust; bronze with gold edging; one cloth accent colour per style.
Well-known franchises served as mood only; no helmet, emblem or signature silhouette was meant to be reproduced.

## Known weak points

- Cloth is rigid: tabard, skirt and cape do not follow a stride. Only one pose was looked at, by eye.
- The backs of the thighs are open to the undersuit, with straps, in styles A and C.
- Rust is made of coloured faces, so its patches have jagged edges close up.
- The slim body is a trial: the kit has no such body type yet, and its joints were not checked.
