"""Tests of kit_split.py (pure rules of export_hero.py --kit): python -I tools/gen/characters/test_kit_split.py"""
import sys
import unittest
from pathlib import Path

sys.dont_write_bytecode = True
sys.path.insert(0, str(Path(__file__).resolve().parent))
import kit_split as ks  # noqa: E402

A, B = "dwarf_alpha_v1", "dwarf_beta_v1"


def face(x, colour=(1.0, 1.0, 1.0)):
    return (((x, 0, 0), (x, 1, 0), (x, 0, 1)), colour, None)


class Classify(unittest.TestCase):
    def test_skin_hair_fixed(self):
        self.assertEqual(ks.classify("Orc_Body_Skin", "OrcV_Skin_dwarf_tan"), ("skin", "skin"))
        self.assertEqual(ks.classify("Orc_Body_SkinDark", "OrcV_SkinDark_dwarf_tan"), ("skin", "skinShade"))
        self.assertEqual(ks.classify("DwarfH_Beard", "DwarfH_HairBlack"), ("hair", "hair"))
        self.assertEqual(ks.classify("DwarfH_BeardGrey", "DwarfH_BeardGrey"), ("hair", "hairSide"))
        self.assertEqual(ks.classify("Orc_Body_Eye", "DwarfH_EyeWhite"), ("fixed", None))
        self.assertEqual(ks.classify("OrcV_Gold", "DwarfH_Bronze"), ("fixed", None))

    def test_covered_skin_is_fixed(self):
        self.assertEqual(ks.classify("Orc_Body_Skin", "DwarfH_Linen"), ("fixed", None))

    def test_ratio_multiplies_back(self):
        r = ks.ratio((0.4, 0.2, 0.1), (0.8, 0.4, 0.2))
        self.assertEqual(r, [0.5, 0.5, 0.5])
        with self.assertRaises(ValueError):
            ks.ratio((0.9, 0.2, 0.1), (0.8, 0.4, 0.2))  # brighter than the tint: cannot be tinted


class Slots(unittest.TestCase):
    OPTIONS = {"face": ["f1"], "headgear": ["helm", "knot"], "beard": ["full"]}

    def test_slot_of(self):
        self.assertEqual(ks.slot_of("Head", None, self.OPTIONS), ("face", None))
        self.assertEqual(ks.slot_of("LeftHand", None, self.OPTIONS), ("body", None))
        self.assertEqual(ks.slot_of("Head", "knot", self.OPTIONS), ("headgear", "knot"))  # dwarf hair lives with the headgear
        self.assertEqual(ks.slot_of("Head", "full", self.OPTIONS), ("beard", "full"))
        self.assertEqual(ks.slot_of("UpperTorso", "apron", self.OPTIONS), ("outfit", None))

    def test_names(self):
        self.assertEqual(ks.mesh_name("body", "dwarf", "LeftHand", "skin", "skin"), "body__dwarf__LeftHand__skin")
        self.assertEqual(ks.mesh_name("face", "f1", "Head", "hair", "hairSide"), "face__f1.side__Head__hair")
        self.assertEqual(ks.mesh_name("beard", "full", "Head", "fixed", None, "alpha"), "beard__full.alpha__Head__fixed")
        self.assertEqual(ks.short_id("dwarf_snow_ranger_v1"), "snow_ranger")


class Partition(unittest.TestCase):
    def test_shared_body_and_colourways(self):
        rows = lambda way, cloth, gold: {  # noqa: E731
            ("body", "dwarf", "Torso", "skin", "skin"): [face(0)],
            ("body", "dwarf", "Torso", "fixed", None): [face(1, cloth)],
            ("body", "dwarf", "LeftHand", "fixed", None): [face(2)],
            ("beard", "full", "Head", "hair", "hair"): [face(3)],
            ("beard", "full", "Head", "fixed", None): [face(4, gold)],
            ("outfit", way, "Torso", "fixed", None): [face(5)]}
        meshes, names = ks.partition({A: rows("alpha", (0.1, 0, 0), (0.5, 0, 0)),
                                     B: rows("beta", (0.2, 0, 0), (0.6, 0, 0))})
        self.assertIn("body__dwarf__Torso__skin", meshes)  # identical: one mesh
        self.assertIn("body__dwarf__LeftHand__fixed", meshes)
        self.assertNotIn("body__dwarf__Torso__fixed", meshes)  # palette cloth: part of each outfit
        self.assertEqual(len(meshes["outfit__alpha__Torso__fixed"][1]), 2)
        self.assertEqual([n for n in names[A] if n.startswith("beard")],
                         ["beard__full__Head__hair", "beard__full.alpha__Head__fixed"])
        self.assertIn("beard__full.beta__Head__fixed", names[B])

    def test_override_part_belongs_to_outfit(self):
        rows = {("body", "dwarf", "Leg", "fixed", None): [face(0)]}
        other = {("body", "dwarf", "Leg", "skin", "skin"): [face(1)]}
        meshes, names = ks.partition({A: rows, B: other}, {(A, "Leg")})
        self.assertEqual(names[A], ["outfit__alpha__Leg__fixed"])
        self.assertEqual(names[B], ["body__dwarf__Leg__skin"])
        self.assertEqual(len(meshes), 2)

    def test_content_ignores_face_order(self):
        self.assertEqual(ks.content_key([face(0), face(1)]), ks.content_key([face(1), face(0)]))


class Lua(unittest.TestCase):
    def test_literal(self):
        self.assertEqual(ks.lua({"a": [1, 2.00001], "b.c": True, "n": []}),
                         '{\n\ta = { 1, 2.0 },\n\t["b.c"] = true,\n\tn = {},\n}')


if __name__ == "__main__":
    unittest.main()
