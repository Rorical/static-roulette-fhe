"""The surfaces the room is made of: 1970s listening-post equipment, worn.

Names matter where the game recolours a part at run time: the game finds
those parts by object name, and every such part has a material of its own.
"""

from shapes import material


def walnut():
    return material("Walnut", (0.11, 0.055, 0.03), roughness=0.55)


def felt():
    return material("Felt", (0.025, 0.06, 0.045), roughness=0.95)


def cream_enamel():
    return material("CreamEnamel", (0.42, 0.37, 0.27), roughness=0.45)


def green_enamel():
    return material("GreenEnamel", (0.07, 0.11, 0.08), roughness=0.5, metallic=0.2)


def grey_enamel():
    return material("GreyEnamel", (0.09, 0.095, 0.09), roughness=0.55, metallic=0.25)


def navy_enamel():
    return material("NavyEnamel", (0.03, 0.05, 0.1), roughness=0.45, metallic=0.2)


def bakelite():
    return material("Bakelite", (0.012, 0.01, 0.008), roughness=0.5)


def rubber():
    return material("Rubber", (0.012, 0.012, 0.012), roughness=0.9)


def leather():
    return material("Leather", (0.04, 0.022, 0.014), roughness=0.7)


def aluminium():
    return material("Aluminium", (0.5, 0.5, 0.48), roughness=0.55, metallic=1.0)


def chrome():
    return material("Chrome", (0.75, 0.75, 0.75), roughness=0.15, metallic=1.0)


def iron():
    return material("Iron", (0.08, 0.075, 0.07), roughness=0.6, metallic=0.8)


def dark_plastic():
    return material("DarkPlastic", (0.03, 0.03, 0.032), roughness=0.5)


def black_slot():
    return material("BlackSlot", (0.004, 0.004, 0.004), roughness=0.9)


def paper():
    return material("Paper", (0.6, 0.56, 0.46), roughness=0.85)


def signal_red():
    return material("SignalRed", (0.35, 0.02, 0.015), roughness=0.4)


def oxblood():
    return material("Oxblood", (0.12, 0.02, 0.018), roughness=0.6)


def hazard_yellow():
    return material("HazardYellow", (0.5, 0.36, 0.02), roughness=0.5)


def foam_orange():
    return material("FoamOrange", (0.6, 0.18, 0.03), roughness=0.95)


def rope():
    return material("Rope", (0.22, 0.15, 0.08), roughness=0.95)


def smoked_glass():
    return material("SmokedGlass", (0.02, 0.02, 0.02), roughness=0.1, alpha=0.45)


def clear_glass():
    return material("ClearGlass", (0.6, 0.6, 0.6), roughness=0.05, alpha=0.12)


def tape_brown():
    return material("TapeBrown", (0.07, 0.035, 0.015), roughness=0.4)


def lamp_bulb():
    return material("LampBulb", (1.0, 0.85, 0.6), emission=(1.0, 0.8, 0.55), emission_strength=6.0)


def amber_glow():
    return material("AmberGlow", (0.9, 0.45, 0.08), emission=(1.0, 0.45, 0.05), emission_strength=2.0)


def green_glow():
    return material("GreenGlow", (0.2, 0.6, 0.15), emission=(0.2, 0.9, 0.2), emission_strength=1.5)
