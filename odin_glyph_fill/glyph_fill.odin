package main

import gl "vendor:OpenGL"

Vec2 :: [2]f32
Colour :: [4]f32

// Positions are in original TrueType font units (positive Y is up).
Outline_Point :: struct {
    position: Vec2,
    on_curve: bool,
}
Contour :: []Outline_Point

Glyph_Vertex :: struct {
    position: Vec2,
    uv: Vec2,
}

Glyph_Mesh :: struct {
    vao, vbo: u32,
    stencil_count: i32,
    cover_count: i32,
}

Glyph_Renderer :: struct {
    program: u32,
    loc_origin, loc_viewport, loc_scale, loc_colour: i32,
}

GLYPH_VERT :: `#version 330 core
layout(location = 0) in vec2 a_position;
layout(location = 1) in vec2 a_uv;

uniform vec2 u_origin;     // baseline origin, top-left pixel coordinates
uniform vec2 u_viewport;   // framebuffer pixel dimensions
uniform float u_scale;    // font units -> framebuffer pixels

noperspective out vec2 v_uv;

void main() {
    vec2 pixel = u_origin + u_scale * vec2(a_position.x, -a_position.y);
    vec2 ndc = pixel / u_viewport * vec2(2.0, -2.0) + vec2(-1.0, 1.0);
    gl_Position = vec4(ndc, 0.0, 1.0);
    v_uv = a_uv;
}
`

GLYPH_FRAG :: `#version 330 core
noperspective in vec2 v_uv;
uniform vec4 u_colour;
out vec4 frag_colour;

void main() {
    // Keep the region between the quadratic curve and its chord.
    // Solid triangles have constant uv=(0,1), so they always pass.
    if (v_uv.y < v_uv.x * v_uv.x)
        discard;
    frag_colour = u_colour;
}
`

midpoint :: proc(a, b: Vec2) -> Vec2 {
    return (a + b) * 0.5
}

solid_triangle :: proc(vertices: ^[dynamic]Glyph_Vertex, a, b, c: Vec2) {
    // Preserve orientation! Never sort these points.
    append(vertices, Glyph_Vertex{a, {0, 1}},
                     Glyph_Vertex{b, {0, 1}},
                     Glyph_Vertex{c, {0, 1}})
}

line_segment :: proc(vertices: ^[dynamic]Glyph_Vertex, anchor, a, b: Vec2) {
    solid_triangle(vertices, anchor, a, b)
}

quadratic_segment :: proc(vertices: ^[dynamic]Glyph_Vertex,
                          anchor, a, control, b: Vec2) {
    // Signed fan triangle for the chord a -> b.
    line_segment(vertices, anchor, a, b)
    // Signed correction between the curve and chord.
    append(vertices, Glyph_Vertex{a,       {0,   0}},
                     Glyph_Vertex{control, {0.5, 0}},
                     Glyph_Vertex{b,       {1,   1}})
}

// Convert one CLOSED TrueType contour into signed triangles.
// Handles implied on-curve midpoints and off-curve start/end points.
// Each contour is supplied in its original winding order, without an
// extra duplicated closing point (a duplicate would merely be degenerate).
append_contour :: proc(vertices: ^[dynamic]Glyph_Vertex, points: Contour) {
    n := len(points)
    if n == 0 { return }

    first := points[0]
    last := points[n-1]
    start: Vec2
    i, remaining: int
    if first.on_curve {
        start = first.position
        i, remaining = 1, n-1
    } else if last.on_curve {
        start = last.position
        i, remaining = 0, n-1
    } else {
        start = midpoint(last.position, first.position)
        i, remaining = 0, n
    }

    anchor := start
    current := start
    for remaining > 0 {
        p := points[i]
        if p.on_curve {
            line_segment(vertices, anchor, current, p.position)
            current = p.position
            i += 1
            remaining -= 1
            continue
        }

        endpoint := start
        consumed := 1
        if remaining > 1 {
            next := points[i+1]
            if next.on_curve {
                endpoint = next.position
                consumed = 2
            } else {
                endpoint = midpoint(p.position, next.position)
            }
        }
        quadratic_segment(vertices, anchor, current, p.position, endpoint)
        current = endpoint
        i += consumed
        remaining -= consumed
    }
    line_segment(vertices, anchor, current, start)
}

// Build in font units, upload once, then reuse at arbitrary scales.
// The cover must enclose ALL stencil geometry, not merely the tight
// curve bounds, so use the generated control/anchor vertex bounds.
create_glyph_mesh :: proc(contours: []Contour) -> Glyph_Mesh {
    vertices: [dynamic]Glyph_Vertex
    defer delete(vertices)
    for contour in contours {
        append_contour(&vertices, contour)
    }
    if len(vertices) == 0 { return {} }

    mesh := Glyph_Mesh{stencil_count = i32(len(vertices)), cover_count = 6}
    lo := vertices[0].position
    hi := lo
    for vertex in vertices {
        lo.x = min(lo.x, vertex.position.x)
        lo.y = min(lo.y, vertex.position.y)
        hi.x = max(hi.x, vertex.position.x)
        hi.y = max(hi.y, vertex.position.y)
    }
    if lo.x == hi.x || lo.y == hi.y { return {} }
    // Pad by one font unit to avoid exact coincident cover boundaries.
    lo -= Vec2{1, 1}
    hi += Vec2{1, 1}
    a := lo
    b := Vec2{hi.x, lo.y}
    c := hi
    d := Vec2{lo.x, hi.y}
    solid_triangle(&vertices, a, b, c)
    solid_triangle(&vertices, a, c, d)

    gl.GenVertexArrays(1, &mesh.vao)
    gl.GenBuffers(1, &mesh.vbo)
    gl.BindVertexArray(mesh.vao)
    gl.BindBuffer(gl.ARRAY_BUFFER, mesh.vbo)
    gl.BufferData(gl.ARRAY_BUFFER, len(vertices)*size_of(Glyph_Vertex),
                  raw_data(vertices[:]), gl.STATIC_DRAW)
    gl.VertexAttribPointer(0, 2, gl.FLOAT, false, i32(size_of(Glyph_Vertex)), 0)
    gl.EnableVertexAttribArray(0)
    gl.VertexAttribPointer(1, 2, gl.FLOAT, false, i32(size_of(Glyph_Vertex)),
                           uintptr(offset_of(Glyph_Vertex, uv)))
    gl.EnableVertexAttribArray(1)
    gl.BindVertexArray(0)
    gl.BindBuffer(gl.ARRAY_BUFFER, 0)
    return mesh
}

destroy_glyph_mesh :: proc(mesh: ^Glyph_Mesh) {
    if mesh.vao != 0 { gl.DeleteVertexArrays(1, &mesh.vao) }
    if mesh.vbo != 0 { gl.DeleteBuffers(1, &mesh.vbo) }
    mesh^ = {}
}

create_glyph_renderer :: proc() -> (Glyph_Renderer, bool) {
    program, ok := gl.load_shaders_source(GLYPH_VERT, GLYPH_FRAG)
    if !ok { return {}, false }
    renderer := Glyph_Renderer{
        program = program,
        loc_origin = gl.GetUniformLocation(program, "u_origin"),
        loc_viewport = gl.GetUniformLocation(program, "u_viewport"),
        loc_scale = gl.GetUniformLocation(program, "u_scale"),
        loc_colour = gl.GetUniformLocation(program, "u_colour"),
    }
    return renderer, true
}

destroy_glyph_renderer :: proc(renderer: ^Glyph_Renderer) {
    if renderer.program != 0 { gl.DeleteProgram(renderer.program) }
    renderer^ = {}
}

// Call once per UI text pass, after binding a framebuffer with >=8 stencil
// bits. This pass owns the low 8 stencil bits and assumes a full viewport.
// Clears stencil only, NOT colour. Re-apply your UI scissor afterwards.
// This renderer owns/changes GL state; restore your UI state after end.
begin_glyph_pass :: proc(renderer: ^Glyph_Renderer, framebuffer_size: Vec2) {
    gl.Disable(gl.SCISSOR_TEST)
    gl.Disable(gl.DEPTH_TEST)
    gl.Disable(gl.CULL_FACE)
    gl.Disable(gl.SAMPLE_ALPHA_TO_COVERAGE)
    gl.Disable(gl.SAMPLE_COVERAGE)
    gl.Disable(gl.SAMPLE_MASK)
    gl.Enable(gl.MULTISAMPLE)
    gl.FrontFace(gl.CCW)
    gl.Enable(gl.STENCIL_TEST)
    gl.StencilMask(0xff)
    gl.ClearStencil(0)
    gl.Clear(gl.STENCIL_BUFFER_BIT)

    gl.Enable(gl.BLEND)
    gl.BlendEquation(gl.FUNC_ADD)
    gl.BlendFuncSeparate(gl.SRC_ALPHA, gl.ONE_MINUS_SRC_ALPHA,
                         gl.ONE, gl.ONE_MINUS_SRC_ALPHA)
    gl.UseProgram(renderer.program)
    gl.Uniform2f(renderer.loc_viewport, framebuffer_size.x, framebuffer_size.y)
}

// Colour is straight RGBA, each component 0..1.
// Position is the baseline in framebuffer pixels, with +Y down.
// Set identical scissor for both draws; do not switch target in between.
draw_glyph :: proc(renderer: ^Glyph_Renderer, mesh: ^Glyph_Mesh,
                   origin: Vec2, scale: f32, colour: Colour) {
    if mesh.stencil_count == 0 || scale <= 0 { return }
    gl.BindVertexArray(mesh.vao)
    gl.Uniform2f(renderer.loc_origin, origin.x, origin.y)
    gl.Uniform1f(renderer.loc_scale, scale)
    gl.Uniform4f(renderer.loc_colour, colour.x, colour.y, colour.z, colour.w)

    // Pass 1: accumulate signed winding numbers; no colour writes.
    gl.ColorMask(false, false, false, false)
    gl.StencilFunc(gl.ALWAYS, 0, 0xff)
    gl.StencilOpSeparate(gl.FRONT, gl.KEEP, gl.KEEP, gl.INCR_WRAP)
    gl.StencilOpSeparate(gl.BACK, gl.KEEP, gl.KEEP, gl.DECR_WRAP)
    gl.DrawArrays(gl.TRIANGLES, 0, mesh.stencil_count)

    // Pass 2: paint nonzero samples exactly once and reset their stencil.
    gl.ColorMask(true, true, true, true)
    gl.StencilFunc(gl.NOTEQUAL, 0, 0xff)
    gl.StencilOp(gl.KEEP, gl.KEEP, gl.ZERO)
    gl.DrawArrays(gl.TRIANGLES, mesh.stencil_count, mesh.cover_count)
}

end_glyph_pass :: proc() {
    gl.Disable(gl.STENCIL_TEST)
    gl.StencilMask(0xff)
    gl.StencilFunc(gl.ALWAYS, 0, 0xff)
    gl.StencilOp(gl.KEEP, gl.KEEP, gl.KEEP)
    gl.ColorMask(true, true, true, true)
    gl.BindVertexArray(0)
    gl.UseProgram(0)
    // Depth, culling, blending, scissor etc. are caller-owned after this.
}
