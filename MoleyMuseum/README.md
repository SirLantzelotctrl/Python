# Moley Museum

A Roblox digging simulator. Players dig fossils out of a shared pit, clean them to reveal
their rarity, display them in their own museum and earn Tickets from NPC visitors.

## Mascot reference (step 1, approved)

**Concept 1, "The Classic"**: Moley, a nearly round dark-brown mole with huge pink paws,
a dented yellow miner helmet with a glowing headlamp, paws on hips and a confident smile.
Chunky vinyl-toy proportions, front three-quarter view.

- Higgsfield job: `8baec690-4d69-4b8a-964e-2be4e6268cd9`
- Image: https://d8j0ntlcm91z4.cloudfront.net/user_3Na2pRSG0iwPbmA3IsVxp0ZrTAh/hf_20261217_014030_8baec690-4d69-4b8a-964e-2be4e6268cd9.png

All later art, the 3D model and the TikTok shots use this image as the reference.

## Build passes

| Pass | File | What it does |
|------|------|--------------|
| 2a World | `studio/01_BuildWorld.lua` | Canyon town at sunset, spawn plaza, 6 museum plots x 8 pedestals, 5-layer dig pit, cleaning table, shovel shop |
| 2b Core loop | _next_ | Digging, backpack, cleaning, visitors, Tickets, shop, UI, saving |
| 2c Progression | _later_ | Rarities, skeleton sets, cave-ins, Grand Reopening prestige |

### Running pass 2a

1. Open the place in Roblox Studio.
2. **View > Command Bar**, paste all of `studio/01_BuildWorld.lua`, press **Enter**.
3. The Output should say `[MoleyMuseum] World built: 2091 parts, 18 lights.`
4. Press **Play**.

You can run it again at any time: it deletes and rebuilds `Workspace.MoleyMuseum`, and Ctrl+Z
undoes it. It removes the template `Baseplate` and `SpawnLocation`, replaces any Atmosphere
and Sky in Lighting, and clears terrain inside the dig pit volume.

### World layout (north is -Z)

```
Workspace.MoleyMuseum
  Environment   Ground, Desert, CanyonWalls, Mesas, Rocks, Cacti
  Paths         paths from the plaza to the pit, shops, museums and gate
  SpawnPlaza    Floor, SpawnLocation (faces the pit), BoneSculpture, Lamps, Benches, Signpost
  DigPit        Walls (strata per layer), Bedrock, Ladders, LayerDecor, Rim (fence, lamps, arch, mine cart),
                Blocks/Layer_1_Dirt .. Layer_5_Void (10 x 10 x 2 blocks each), SurfacePoint
  CleaningTable InteractPoint, RevealPoint
  ShovelShop    ShovelRack, ShopkeeperSpot (Moley stands here in pass 3), InteractPoint
  MuseumPlots   Plot_1..Plot_6 (attrs PlotId, OwnerUserId, Theme)
                  Structure (walls, columns, OwnerSign/OwnerLabel, TicketBooth)
                  Pedestals/Pedestal_1..8 (Cap.DisplayPoint, Plinth.ViewPoint, attr Occupied)
                  ClaimPad, VisitorEntry
  Town          Houses, WaterTower, CanyonGate
  Markers       VisitorSpawn (at the canyon gate), PlazaCenter
```

Each pit block has the attributes `Layer`, `LayerIndex`, `Row`, `GridX` and `GridZ`, and the
`DigPit` folder has `Grid`, `BlockSize`, `Rows`, `RowsPerLayer` and `Origin`, so later passes
can rebuild the pit from data.

Previews from the offline checker (flat-shaded, cylinders drawn as boxes): `docs/previews/`.

## Offline checker

Roblox Studio isn't reachable from the cloud session, so every Studio script is first run
against a Roblox mock that validates each class, property, value type and Enum item against
the official API dump:

```bash
tools/check.sh studio/01_BuildWorld.lua parts.txt
python3 tools/render_layout.py parts.txt previews/
```

The checker catches API mistakes (a wrong property name, a bad Enum, the wrong value type), but
it is not Studio. Physics, rendering and Play-mode behaviour still need a real Play test.
