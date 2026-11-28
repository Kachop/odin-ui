package main

import gl "vendor:OpenGL"
import glfw "vendor:glfw"

main :: proc() {
    if !glfw.Init() { panic("GLFW initialization failed") }
    defer glfw.Terminate()
    glfw.WindowHint(glfw.CONTEXT_VERSION_MAJOR, 3)
    glfw.WindowHint(glfw.CONTEXT_VERSION_MINOR, 3)
    glfw.WindowHint(glfw.OPENGL_PROFILE, glfw.OPENGL_CORE_PROFILE)
    glfw.WindowHint(glfw.OPENGL_FORWARD_COMPAT, 1)
    glfw.WindowHint(glfw.STENCIL_BITS, 8)
    glfw.WindowHint(glfw.SAMPLES, 4)
    window := glfw.CreateWindow(840, 480, "Odin analytic glyph fill", nil, nil)
    if window == nil { panic("Could not create an OpenGL window") }
    defer glfw.DestroyWindow(window)
    glfw.MakeContextCurrent(window)
    gl.load_up_to(3, 3, glfw.gl_set_proc_address)
    glfw.SwapInterval(1)

    stencil_bits: i32
    gl.GetFramebufferAttachmentParameteriv(gl.FRAMEBUFFER, gl.STENCIL,
        gl.FRAMEBUFFER_ATTACHMENT_STENCIL_SIZE, &stencil_bits)
    if stencil_bits < 8 { panic("At least 8 stencil bits required") }

    renderer, ok := create_glyph_renderer()
    if !ok { panic("Glyph shader compilation/link failed") }
    defer destroy_glyph_renderer(&renderer)

    // Outer is counter-clockwise, inner clockwise. Consecutive off-curve
    // points define implied midpoint vertices. This is a synthetic O.
    outer := [?]Outline_Point{
        {{100, 0}, true}, {{100, 100}, false},
        {{-100, 100}, false}, {{-100, 0}, true},
        {{-100, -100}, false}, {{100, -100}, false},
    }
    inner := [?]Outline_Point{
        {{60, 0}, true}, {{60, -60}, false},
        {{-60, -60}, false}, {{-60, 0}, true},
        {{-60, 60}, false}, {{60, 60}, false},
    }
    o_contours := [?]Contour{outer[:], inner[:]}
    glyph_o := create_glyph_mesh(o_contours[:])
    defer destroy_glyph_mesh(&glyph_o)

    // A concave contour with straight segments; synthetic capital L.
    l := [?]Outline_Point{
        {{0, 0}, true}, {{100, 0}, true}, {{100, 30}, true},
        {{30, 30}, true}, {{30, 150}, true}, {{0, 150}, true},
    }
    l_contours := [?]Contour{l[:]}
    glyph_l := create_glyph_mesh(l_contours[:])
    defer destroy_glyph_mesh(&glyph_l)

    for !glfw.WindowShouldClose(window) {
        w, h := glfw.GetFramebufferSize(window)
        if w > 0 && h > 0 {
            gl.Viewport(0, 0, w, h)
            gl.ClearColor(0.07, 0.09, 0.12, 1)
            gl.Clear(gl.COLOR_BUFFER_BIT)
            // Scale example layout when framebuffer size changes.
            s := min(f32(w)/840, f32(h)/480)
            begin_glyph_pass(&renderer, {f32(w), f32(h)})
            draw_glyph(&renderer, &glyph_o, Vec2{180, 195}*s, 1.1*s, {0.9, 0.92, 1, 1})
            draw_glyph(&renderer, &glyph_o, Vec2{410, 195}*s, 1.1*s, {0.25, 0.7, 1, 0.8})
            draw_glyph(&renderer, &glyph_l, Vec2{610, 285}*s, 1.1*s, {1, 0.65, 0.25, 1})
            draw_glyph(&renderer, &glyph_o, Vec2{180, 385}*s, 0.28*s, {1, 1, 1, 1})
            draw_glyph(&renderer, &glyph_o, Vec2{240, 385}*s, 0.14*s, {1, 1, 1, 1})
            draw_glyph(&renderer, &glyph_o, Vec2{280, 385}*s, 0.07*s, {1, 1, 1, 1})
            end_glyph_pass()
            glfw.SwapBuffers(window)
        }
        glfw.PollEvents()
    }
}
