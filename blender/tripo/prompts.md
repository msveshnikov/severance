# Tripo sources for the characters (2026-12-16)

Made with the Tripo Studio MCP server: `tripo_text_to_model` (family `hd`, `v3.5-20261108`, face_limit 20000,
12000 for the goat, texture `standard`) → `tripo_rig_model` (biped, spec `mixamo`; goat: quadruped) →
`tripo_export_model` (glb, texture_size 1024) → `src/<name>.glb`. Then run `blender/scripts/build_characters_tripo.py`.

All humans share this frame: "Full-body 3D game character, stylized semi-realistic, well detailed. … Standing in a
relaxed A-pose, arms straight and angled 30 degrees away from the body, legs slightly apart, palms facing the thighs.
Single character, clean game-ready model." Negative prompt: "T-pose, bent arms, hands in pockets, base, pedestal,
ground, extra objects, holding objects". The designs are original; no actor or show names in the prompts.

| id | Tripo model (rigged) | Description in the prompt |
|---|---|---|
| mark | 01a27e87-4c8c-779e-9f2b-1f4d6d92b174 | Mediterranean man, late 30s, charcoal suit, white shirt, navy tie, blue lanyard badge, side-parted brown hair, stubble |
| helly | 01a27e8c-fd4d-77c1-ad82-227c7395e36e | young Irish woman, freckles, cobalt blouse, charcoal pencil skirt, pumps, auburn high ponytail, lanyard |
| dylan | 01a27e8c-fee8-7643-9b44-b2bdb89cc9ae | chubby South Asian man, early 30s, sky-blue short-sleeve shirt, navy tie, tortoiseshell glasses, wavy black hair |
| irving | 01a27e8d-1507-775a-9ec7-5d1d405c22b2 | tall Black man, early 60s, navy suit, pocket square, grey hair and mustache |
| milchick | 01a27e8d-11c1-7985-a476-e4235946d772 | slim East Asian floor manager, late 30s, white shirt, slate tie, slicked black hair, thin mustache |
| cobel | 01a27e8d-1738-7112-9727-2eb62283b7b3 | stern Scandinavian woman, mid 50s, steel-blue dress, navy cardigan, silver low bun |
| burt | 01a27e8d-24fb-717c-87ba-6b88bff46baf | Italian-American craftsman, mid 60s, grey shirt, olive apron, bald top, white mustache, wire glasses |
| casey | 01a27e8d-03ff-7bea-8842-86ee6048e508 | slender Latina wellness counselor, early 40s, pale teal dress, honey-blonde bob |
| graner | 01a27e8d-6007-74a4-a690-ca2a86e03152 | heavy-set Polynesian security chief, early 50s, navy suit, radio headset, black glasses |
| keeper | 01a27e8d-31e1-7277-8af8-6cf567bca668 | Middle Eastern animal keeper, early 30s, white lab coat, clogs, brown bun, round glasses |
| kier | 01a27e8d-07c5-76fc-80b0-0a8ba18b5a12 | 19th-century industrialist founder, frock coat, waistcoat, white beard (the wax statue) |
| goat | 01a27e8d-5e10-737f-8282-ee151fe87ecf | fluffy baby goat, white with light brown patches, horn buds (Tripo rig not used) |
