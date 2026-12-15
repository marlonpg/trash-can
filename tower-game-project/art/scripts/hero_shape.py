"""The hero's body proportions, shared by build_hero.py (the body) and body_gear.py (armor that
must fit it). Blender: +Z up, the hero faces -Y, 1 unit = 1 m, his right side is -X.

J: joint name -> (position, (radius_x, radius_y)) of the skin-modifier body.
"""

J = {
    "pelvis": ((0, 0, 0.98), (0.13, 0.095)),
    "spine": ((0, 0, 1.14), (0.12, 0.085)),
    "chest": ((0, 0, 1.32), (0.155, 0.10)),
    "neck": ((0, 0.005, 1.5), (0.048, 0.048)),
    "head": ((0, 0.005, 1.56), (0.05, 0.05)),
}
for _s, _x in (("R", -1), ("L", 1)):
    J[f"shoulder{_s}"] = ((0.2 * _x, 0.0, 1.44), (0.068, 0.068))
    J[f"elbow{_s}"] = ((0.29 * _x, 0.02, 1.18), (0.052, 0.052))
    J[f"wrist{_s}"] = ((0.345 * _x, -0.01, 0.95), (0.036, 0.03))
    J[f"hand{_s}"] = ((0.365 * _x, -0.02, 0.86), (0.045, 0.025))
    J[f"hip{_s}"] = ((0.095 * _x, 0.0, 0.94), (0.095, 0.095))
    J[f"knee{_s}"] = ((0.115 * _x, -0.01, 0.52), (0.064, 0.064))
    J[f"ankle{_s}"] = ((0.125 * _x, 0.01, 0.1), (0.042, 0.042))
    J[f"toe{_s}"] = ((0.13 * _x, -0.12, 0.035), (0.04, 0.03))
