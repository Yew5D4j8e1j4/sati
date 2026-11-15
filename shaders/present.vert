#version 450

// One full-screen triangle, three vertices, no vertex buffer and no uniform
// buffer: everything is derived from gl_VertexIndex. A triangle is used rather
// than two triangles because the diagonal between them would need a fourth
// vertex and, on some hardware, an extra quad of fragments along the seam.
//
// The clip-space corners stretch past the viewport so that the single triangle
// covers it completely:
//
//   (-1, 3) --------- (3, -1)
//         |        /
//         |      /
//   (-1,-1) ---

layout(location = 0) out vec2 out_uv;

void main() {
    // 0 -> (0, 0), 1 -> (2, 0), 2 -> (0, 2), without a branch.
    vec2 corner = vec2(float((gl_VertexIndex << 1) & 2), float(gl_VertexIndex & 2));
    gl_Position = vec4(corner * 2.0 - 1.0, 0.0, 1.0);

    // Texture coordinates put v = 0 at the top of the scene texture, because
    // that is the row the scene pass wrote first: its vertex shader maps y = 0
    // to the top of the target. Clip space has +y up, so v is flipped here.
    out_uv = vec2(corner.x, 1.0 - corner.y);
}
