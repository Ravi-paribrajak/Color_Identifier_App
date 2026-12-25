import Foundation

/// Finds the plain-language name closest to a colour.
enum Names {
    static func nearest(_ p: Pigment) -> String { table.min { $0.1.difference(p) < $1.1.difference(p) }!.0 }

    static let table: [(String, Pigment)] = list.split(separator: "\n").map {
        let s = $0.split(separator: " ", maxSplits: 1)
        return (String(s[1]), Pigment(hex: String(s[0]))!)
    }

    private static let list = """
FFFFFF White
FAF9F6 Paper White
FFFFF0 Ivory
FFFDD0 Cream
F0EAD6 Eggshell
EFE6D5 Oat Milk
E3DAC9 Bone
D9D6CF Pebble
C9C0B1 Oyster
D3D3D3 Light Grey
C0C0C0 Silver
B2BEB5 Ash
A9A9A9 Pewter
8D8F91 Aluminium
808080 Grey
708090 Slate
6B6E70 Graphite
555555 Smoke
36454F Charcoal Blue
3B3B3B Charcoal
2B2B2D Soot
1C1C1E Ink
101010 Black
343434 Jet
483C32 Taupe
8B8589 Stone Mauve
B8A99A Mushroom
A39887 Driftwood
F5F5DC Beige
F5DEB3 Wheat
E8D3A9 Oat
D2B48C Tan
C3B091 Khaki
C2B280 Sand
C19A6B Camel
B5946A Cork
A67B5B Latte
987654 Biscuit
8B7355 Burlap
A0785A Chamois
80604D Cardboard
6F4E37 Coffee
5C4033 Dark Brown
4B3621 Espresso
3D2B1F Bistre
3B2A22 Cocoa
7B3F00 Chocolate
704214 Sepia
8B4513 Saddle Brown
964B00 Brown
954535 Chestnut
80461B Russet
A0522D Sienna
9A4A2B Burnt Sienna
B7410E Rust
B87333 Copper
CD7F32 Bronze
B5651D Caramel
C68E17 Butterscotch
CC7722 Ochre
D2691E Cinnamon
E1A95F Honey
D4AF37 Gold
B8860B Old Gold
C5A03F Brass
996515 Antique Gold
DAA520 Goldenrod
E2725B Terracotta
CB6843 Clay
CC5500 Burnt Orange
E35D1C Persimmon
F28500 Tangerine
FF8C00 Dark Orange
FF7F00 Orange
F77F33 Cosmic Orange
FF9F45 Mango
FFA500 Bright Orange
ED9121 Carrot
FFB347 Apricot
FBCEB1 Pale Apricot
FFE5B4 Peach
FFCBA4 Deep Peach
FF7518 Pumpkin
FF5F1F Neon Orange
E14809 Blaze
FF4500 Orange Red
F94D00 Tangelo
FFBF00 Amber
FFC40C Marigold
F4C430 Saffron
E3A857 Turmeric
FFDB58 Mustard
E1AD01 Dark Mustard
FFD700 Sunflower
FFEF00 Canary
FFFF00 Yellow
FFF44F Lemon
FFFACD Lemon Chiffon
FCE883 Butter
F8DE7E Custard
EEDC82 Flax
E6E200 Highlighter
DFFF00 Chartreuse Yellow
F0FF20 Neon Yellow
FF0000 Red
E32636 Cherry Red
DC143C Crimson
C41E3A Cardinal
B22222 Brick Red
CB4154 Brick
C80815 Venetian Red
A52A2A Red Brown
9B111E Ruby
8B0000 Dark Red
800020 Burgundy
722F37 Wine
6B2C3E Mulberry Wine
800000 Maroon
58111A Oxblood
4A0E17 Black Cherry
FF2400 Scarlet
E34234 Vermilion
FF6347 Tomato
CD5C5C Indian Red
E97451 Burnt Coral
FF7F50 Coral
F88379 Coral Pink
FA8072 Salmon
FFA07A Light Salmon
E9967A Shrimp
FFC0CB Pink
F4C2C2 Baby Pink
FADADD Pale Pink
F7E1E3 Blush White
DE5D83 Blush
E8A0A8 Rose Quartz
D8A39D Dusty Pink
C08081 Old Rose
B76E79 Rose Gold
BC8F8F Rosy Brown
FF69B4 Hot Pink
FF1493 Deep Pink
FF007F Rose
E0115F Raspberry
C72C48 Watermelon
E30B5D Berry
FC6C85 Bubblegum
F78FA7 Flamingo
FF00FF Magenta
C71585 Cerise
D74894 Peony
AA336A Dark Pink
915F6D Mauve Taupe
E0B0FF Mauve
DA70D6 Orchid
C54B8C Fuchsia Rose
EE82EE Violet Pink
DDA0DD Pale Plum
D8BFD8 Thistle
C8A2C8 Lilac
E6E6FA Lavender Mist
B57EDC Lavender
B19CD9 Wisteria
9966CC Amethyst
A020F0 Purple
8A2BE2 Blue Violet
7F00FF Violet
9370DB Soft Purple
7851A9 Royal Purple
6A0DAD Deep Purple
663399 Grape
800080 Plum Purple
8E4585 Plum
673147 Old Plum
614051 Aubergine
4B0082 Indigo
3D1F47 Blackberry
301934 Midnight Purple
CCCCFF Periwinkle
8A8FD6 Bluebell
6A5ACD Slate Blue
483D8B Dark Slate Blue
0000FF Blue
1F3FD1 Ultramarine
0047AB Cobalt
4169E1 Royal Blue
0F52BA Sapphire
2B6CA7 Lake Blue
0066CC Lapis
1E90FF Dodger Blue
007FFF Azure
00BFFF Sky Blue
56A0D3 Carolina Blue
6495ED Cornflower
87CEEB Light Sky Blue
89CFF0 Baby Blue
A9D4EE Pale Blue
B0E0E6 Powder Blue
D6ECF3 Ice Blue
4682B4 Steel Blue
5D8AA8 Air Force Blue
6F8FAF Denim
3E5C82 Washed Navy
2A52BE Cerulean Blue
007BA7 Cerulean
21618C Ocean
1D3557 Deep Navy
000080 Navy
191970 Midnight Blue
14213D Ink Navy
0B1522 Blue Black
003153 Prussian Blue
4F6272 Storm
7C98AB Dusty Blue
A2B5C5 Fog Blue
00FFFF Cyan
00B7EB Process Cyan
40E0D0 Turquoise
30B5B0 Lagoon
7FDBD4 Pale Turquoise
008B8B Dark Cyan
008080 Teal
1F5F66 Deep Teal
014D4E Petrol
0B3B3C Dark Petrol
5F9EA0 Cadet Blue
7FFFD4 Aquamarine
D0F0E8 Mint Cream
98FF98 Mint
AAE0C2 Pale Mint
3EB489 Spearmint
00A86B Jade
2E8B57 Sea Green
009E60 Shamrock
50C878 Emerald
00FF7F Spring Green
00FF00 Neon Green
00C82C Vivid Green
32CD32 Lime Green
BFFF00 Lime
9ACD32 Yellow Green
8DB600 Apple Green
7CFC00 Lawn Green
A4C639 Android Green
008000 Green
228B22 Forest Green
1B6B35 Christmas Green
006400 Dark Green
14452F Bottle Green
01411C British Racing Green
0F2A1D Pine Black
4F7942 Fern
568203 Avocado
4B5320 Army Green
556B2F Dark Olive
808000 Olive
6B8E23 Olive Drab
9A9A52 Moss Yellow
8A9A5B Moss
87A96B Asparagus
93C572 Pistachio
C3D9A2 Pale Pistachio
D0F0C0 Tea Green
9CAF88 Sage
B7C4AE Pale Sage
77815C Lichen
8FBC8F Sea Foam
40826D Viridian
4A6B5D Eucalyptus
2F4F4F Dark Slate
3A4A3F Deep Lichen
"""
}
