"""Measured overlaps and findings of the human hero kits (data for hero_human_kit.py).

Each cap is the triangle-pair count the QA measured; a higher count or a stale entry fails the build."""
CROSS = {
    "m": {
        ('human_m_way_wraps', 'human_m_way_skirt'):
            (22,
             'hanging forearm guards rest against the hip layers; higher since the forearm was widened towards the wrist'),
        ('human_m_trap_bracers', 'human_m_trap_coat'):
            (11,
             'hanging forearm guards rest against the hip layers; higher since the forearm was widened towards the wrist'),
        ('human_m_mil_bracers', 'human_m_mil_belt'):
            (46,
             'hanging forearm guards rest against the hip layers; higher since the forearm was widened towards the wrist'),
        ('human_m_mil_bracers', 'human_m_mil_skirt'):
            (18, 'hanging forearm guards rest against the hip layers'),
        ('human_m_mil_gambeson', 'human_m_mil_belt'):
            (30, 'layered garments of one outfit seat into each other'),
        ('human_m_mil_gambeson', 'human_m_mil_skirt'):
            (109, 'layered garments of one outfit seat into each other'),
        ('human_m_trap_bracers', 'human_m_trap_belt'):
            (28,
             'hanging forearm guards rest against the hip layers; higher since the forearm was widened towards the wrist'),
        ('human_m_way_wraps', 'human_m_way_belt'):
            (34,
             'hanging forearm guards rest against the hip layers; higher since the forearm was widened towards the wrist'),
    },
    "f": {
        ('human_f_mil_bracers', 'human_f_mil_belt'):
            (64, 'hanging forearm guards rest against the hip layers'),
        ('human_f_mil_bracers', 'human_f_mil_skirt'):
            (114,
             'hanging forearm guards rest against the hip layers; higher since the forearm was widened towards the wrist'),
        ('human_f_mil_gambeson', 'human_f_mil_belt'):
            (74, 'layered garments of one outfit seat into each other'),
        ('human_f_mil_gambeson', 'human_f_mil_bracers'):
            (20, 'layered garments of one outfit seat into each other'),
        ('human_f_mil_gambeson', 'human_f_mil_skirt'):
            (99, 'layered garments of one outfit seat into each other'),
        ('human_f_trap_bracers', 'human_f_trap_belt'):
            (69, 'hanging forearm guards rest against the hip layers'),
        ('human_f_trap_bracers', 'human_f_trap_coat'):
            (80,
             'hanging forearm guards rest against the hip layers; higher since the forearm was widened towards the wrist'),
        ('human_f_trap_jerkin', 'human_f_trap_bracers'):
            (20, 'layered garments of one outfit seat into each other'),
        ('human_f_way_tunic', 'human_f_way_wraps'):
            (22, 'the hem of the lower garment hangs over the top of the shin wrapping'),
        ('human_f_way_wraps', 'human_f_way_belt'):
            (94,
             'hanging forearm guards rest against the hip layers; higher since the forearm was widened towards the wrist'),
        ('human_f_way_wraps', 'human_f_way_skirt'):
            (116,
             'hanging forearm guards rest against the hip layers; higher since the forearm was widened towards the wrist'),
    },
}
PAIRS = {
    "m": {
        ('human_m_beard_full', 'human_m_hood', 'same'):
            (8, 'the beard sides tuck under the hood edge'),
        ('boots', 'boots', 'cross'):
            (59, 'left and right boot shafts and soles meet at the middle in the narrow human stance'),
        ('hero_boots', 'hero_boots', 'cross'):
            (58, 'left and right boot shafts and soles meet at the middle in the narrow human stance'),
        ('human_m_beard_boxed', 'human_m_shoulder', 'same'):
            (61, 'hair and beard roots interlock below the ear'),
        ('human_m_beard_long', 'human_m_hood', 'same'):
            (65, 'the beard sides tuck under the hood edge'),
        ('human_m_beard_long', 'human_m_mil_collar', 'cross'):
            (121, 'the long beard lies on the collar'),
        ('human_m_beard_long', 'human_m_trap_mantle', 'cross'):
            (24, 'the long beard lies on the collar'),
        ('human_m_guards', 'human_m_mil_skirt', 'cross'):
            (46, 'the hem of the lower garment hangs over the top of the shin wrapping'),
        ('human_m_guards', 'human_m_smith_apron', 'cross'):
            (98, 'the hem of the lower garment hangs over the top of the shin wrapping'),
        ('human_m_guards', 'human_m_trap_coat', 'cross'):
            (62, 'the hem of the lower garment hangs over the top of the shin wrapping'),
        ('human_m_guards', 'human_m_way_skirt', 'cross'):
            (78, 'the hem of the lower garment hangs over the top of the shin wrapping'),
        ('human_m_mil_collar', 'human_m_mil_shoulders', 'cross'):
            (50, 'layered garments of one outfit seat into each other'),
        ('human_m_mil_gambeson', 'human_m_mil_shoulders', 'cross'):
            (90, 'layered garments of one outfit seat into each other'),
        ('human_m_mil_skirt', 'human_m_wraps', 'cross'):
            (74, 'the hem of the lower garment hangs over the top of the shin wrapping'),
        ('human_m_smith_apron', 'human_m_wraps', 'cross'):
            (237, 'the hem of the lower garment hangs over the top of the shin wrapping'),
        ('human_m_trap_coat', 'human_m_wraps', 'cross'):
            (169, 'the hem of the lower garment hangs over the top of the shin wrapping'),
        ('human_m_trap_jerkin', 'human_m_trap_shoulders', 'cross'):
            (76, 'layered garments of one outfit seat into each other'),
        ('human_m_trap_mantle', 'human_m_trap_shoulders', 'cross'):
            (289, 'layered garments of one outfit seat into each other'),
        ('human_m_way_skirt', 'human_m_wraps', 'cross'):
            (160, 'the hem of the lower garment hangs over the top of the shin wrapping'),
        ('human_m_way_sleeves', 'human_m_way_tunic', 'cross'):
            (126, 'layered garments of one outfit seat into each other'),
    },
    "f": {
        ('boots', 'boots', 'cross'):
            (58, 'left and right boot shafts and soles meet at the middle in the narrow human stance'),
        ('hero_boots', 'hero_boots', 'cross'):
            (60, 'left and right boot shafts and soles meet at the middle in the narrow human stance'),
        ('human_f_braids', 'human_f_mil_collar', 'cross'):
            (95, 'layered garments of one outfit seat into each other'),
        ('human_f_braids', 'human_f_smith_bib', 'cross'):
            (238, 'layered garments of one outfit seat into each other'),
        ('human_f_guards', 'human_f_mil_skirt', 'cross'):
            (18, 'the hem of the lower garment hangs over the top of the shin wrapping'),
        ('human_f_guards', 'human_f_smith_apron', 'cross'):
            (99, 'the hem of the lower garment hangs over the top of the shin wrapping'),
        ('human_f_guards', 'human_f_trap_coat', 'cross'):
            (66, 'the hem of the lower garment hangs over the top of the shin wrapping'),
        ('human_f_guards', 'human_f_way_skirt', 'cross'):
            (84, 'the hem of the lower garment hangs over the top of the shin wrapping'),
        ('human_f_mil_collar', 'human_f_mil_shoulders', 'cross'):
            (58, 'layered garments of one outfit seat into each other'),
        ('human_f_mil_gambeson', 'human_f_mil_shoulders', 'cross'):
            (90, 'layered garments of one outfit seat into each other'),
        ('human_f_mil_skirt', 'human_f_wraps', 'cross'):
            (36, 'the hem of the lower garment hangs over the top of the shin wrapping'),
        ('human_f_smith_apron', 'human_f_wraps', 'cross'):
            (249, 'the hem of the lower garment hangs over the top of the shin wrapping'),
        ('human_f_trap_coat', 'human_f_wraps', 'cross'):
            (153, 'the hem of the lower garment hangs over the top of the shin wrapping'),
        ('human_f_trap_jerkin', 'human_f_trap_shoulders', 'cross'):
            (70, 'layered garments of one outfit seat into each other'),
        ('human_f_trap_mantle', 'human_f_trap_shoulders', 'cross'):
            (330, 'layered garments of one outfit seat into each other'),
        ('human_f_way_skirt', 'human_f_wraps', 'cross'):
            (238, 'the hem of the lower garment hangs over the top of the shin wrapping'),
        ('human_f_way_sleeves', 'human_f_way_tunic', 'cross'):
            (98, 'layered garments of one outfit seat into each other'),
    },
}
# named exemptions: key -> cap = measured count (islands, needle faces, poking vertices of the worst instance); a higher
# count or a stale entry fails the build
def _heads(sex, faces, islands):
    return {f"body.Head.human_{sex}_{face}": islands for face in faces}


EXEMPT = {
    "m": {
        "headSlivers": _heads("m", ("plain", "weathered", "scarred", "veteran"), 5),
        "hairNeedles": {"human_m_crop": 30, "human_m_shoulder": 127, "human_m_side-part": 25, "human_m_swept": 52},
        "peltPokes": {},
    },
    "f": {
        "headSlivers": _heads("f", ("plain", "weathered", "scarred", "browcut"), 9),
        "hairNeedles": {"human_f_braids": 27, "human_f_bun": 44, "human_f_ponytail": 61, "human_f_wavy": 214},
        "peltPokes": {("human_f_trap_jerkin", "human_f_trap_mantle"): 1, ("human_f_wavy", "human_f_trap_mantle"): 7},
    },
}
WRIST = {'m': {'Left': 53, 'Right': 55}, 'f': {'Left': 61, 'Right': 61}}
