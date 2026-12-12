"""GLSL adapter for the shared Pet.metal. Only the entry points and ABI differ."""

import re
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
HEADER = """#version 430 core
#define FRAME_SPAN 162.0
#define M_PI_F 3.141592654
#define M_PI_2_F 1.570796327
#define saturate(x) clamp(x,0.0,1.0)
#define powr pow
#define rsqrt inversesqrt
#define atan2 atan
float copysign(float x,float y) { return y < 0 ? -abs(x):abs(x); }
"""


# Keep the original argument list of the helper functions. Entry points
# instead see GLSL uniform blocks and shader storage buffers.
def load():
    src = (ROOT / "Source/Pet.metal").read_text()
    src = src[src.index("struct Point") :]
    src = re.sub(r"\[\[.*?\]\]", "", src)
    src = re.sub(r"\b(?:half|float)([234])\b", r"vec\1", src)
    src = re.sub(r"thread (\w+)&", r"inout \1", src)
    src = src.replace("constant Pose& pose", "Pose pose").replace(
        "constant float4x4* bones", "mat4 bones[12]"
    )
    src = src.replace("discard_fragment()", "discard").replace("uint id", "int id")
    src = src.replace("uint k=id%5", "int k=id%5").replace("uint(detail.y)", "int(detail.y)")
    src = src.replace("Pixel result={", "Pixel result=Pixel(")
    src = re.sub(r"(Pixel result=.*?)\};", r"\1);", src)
    src = re.sub(
        r"return \{(.*)\};",
        lambda m: "return " + ("Fibre" if "vec4" in m[1] else "ToothVertex") + "(" + m[1] + ");",
        src,
    )
    src = re.sub(r"hairs\[id\]=\{(.*)\};", r"hairs[id]=Hair(\1);", src)
    entries = {}

    def entry(m):
        stage, kind, name, args, body = m.groups()
        if stage == "kernel":
            entries[name] = (
                "",
                "void main(){uint id=gl_GlobalInvocationID.x; if(id>=uint(roots.length())) return;"
                + body
                + "}\n",
            )
        else:
            params = "int index" if name == "sculpture" else "int id"
            if stage == "fragment":
                params = args.split(",")[0]
            entries[name] = (kind, f"{kind} {name}({params})" + "{" + body + "}\n")
        return ""

    # Stage bodies end at a non-indented closing brace, except the one-line fibre fragment.
    src = src.replace("{ return i.shade; }", "{ return i.shade;\n}")
    src = re.sub(
        r"^(vertex|fragment|kernel) (\w+) (\w+)\((.*?)\)\s*\{(.*?)^\}",
        entry,
        src,
        flags=re.M | re.S,
    )
    return HEADER + src, entries


COMMON, ENTRIES = load()
POINTS = "layout(std430,binding=0) readonly buffer Mesh { Point points[]; };\n"
COMB = (
    COMMON
    + POINTS
    + """
layout(local_size_x=64) in;
layout(std430,binding=1) readonly buffer Triangles { uint indices[]; };
layout(std430,binding=2) readonly buffer Roots { uint roots[]; };
layout(std430,binding=3) writeonly buffer Coat { Hair hairs[]; };
uniform uint variant;
"""
    + ENTRIES["comb"][1]
)


def program(name):
    kind, vert = ENTRIES[name]
    fragment = {"strand": "fibre", "teeth": "enamel"}.get(name, "paint")
    shared = COMMON + "layout(std140,binding=0) uniform Animation { Pose pose; mat4 bones[12]; };\n"
    buffers = {
        "sculpture": POINTS,
        "strand": """
layout(std430,binding=0) readonly buffer Coat { Hair hair[]; };
uniform vec2 detail;
""",
    }
    vs = (
        shared
        + buffers.get(name, "")
        + f"out {kind} pixel;\n"
        + vert
        + """
void main(){
    pixel = """
        + name
        + """(gl_VertexID);
    gl_Position = pixel.position;
    gl_Position.z = 2.0 * gl_Position.z - gl_Position.w;
}
"""
    )
    fs = shared + f"in {kind} pixel; out vec4 colorOut;\n" + ENTRIES[fragment][1]
    fs += "void main(){ colorOut = " + fragment + "(pixel); }"
    return dict(vertex_shader=vs, fragment_shader=fs)
