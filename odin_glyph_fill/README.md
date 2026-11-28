# Analytic TrueType glyph fill (Odin + OpenGL 3.3)

`glyph_fill.odin` is the renderer. `demo.odin` is a GLFW test application
using a synthetic curved O and concave L, so it needs no font or TTF parser.
The shader sources are embedded in the renderer.

## Run the demo

Install Odin with its vendor OpenGL/GLFW bindings and the required system
OpenGL/GLFW dependencies. From this directory:

```sh
odin run .
```

You should see two large rings with transparent centres, an orange L, and
three progressively smaller white rings. The example requests an OpenGL
3.3 core context, 8 stencil bits, and 4x MSAA. The renderer requires stencil;
MSAA is optional. No external asset files are needed.

## Integrate into your UI framework

1. Move `glyph_fill.odin` into your renderer package and change the package
   declaration if necessary. The demo is optional.
2. Once the OpenGL context is current and the function bindings are loaded,
   call `create_glyph_renderer()` and check its success flag.
3. Convert each parsed contour to a slice of `Outline_Point`, with positions
   in original font units, Y up, and the original point order preserved.
   Consecutive off-curve points are handled by the contour builder. Resolve
   composite glyph transforms into a single contour collection beforehand.
4. Call `create_glyph_mesh(contours)` once per glyph and cache the returned
   handle by font and glyph ID. Do not rebuild it at each size or frame.
5. Bind a framebuffer with at least 8 stencil bits and a full-framebuffer
   viewport. Call `begin_glyph_pass(&renderer, framebuffer_size)` once.
   Reapply your UI scissor after this call if needed.
6. Use `draw_glyph(&renderer, &mesh, baseline, scale, colour)` for each
   glyph, where `scale = framebuffer_font_size / units_per_em` and
   `baseline` is in framebuffer pixels, measured from the top-left.
   Advance the pen using the font metrics or shaping results separately.
   Colours are straight RGBA in 0..1.
7. Call `end_glyph_pass()` and restore your framework's other GL state.
8. At shutdown or cache eviction, call `destroy_glyph_mesh` for each unique
   GPU mesh and `destroy_glyph_renderer` while the context is still alive.

The stencil pass uses the low 8 stencil bits as a winding accumulator. It
must own those bits. It clears them once per text pass, and the cover draw
resets each glyph's nonzero stencil samples. Do not use the same bits for a
UI clipping mask during the text pass. Scissor clipping is compatible if
unchanged between the stencil and cover draw. Do not interleave the two
passes of different glyphs unless you explicitly handle overlaps.

## Quality and performance

The shader evaluates quadratics analytically rather than flattening them.
This is geometric correctness, not TrueType bytecode hinting, dropout
control, shaping, or a complete production text system. Standard OpenGL
3.3 MSAA improves triangle edges, but the fragment shader's curve discard
may still be evaluated only once per pixel. For more consistent curve AA,
use a supersampled framebuffer (then downsample), or on OpenGL 4.0+ enable
`SAMPLE_SHADING` and `MinSampleShading(1.0)` on a multisampled target.
Make sure the same per-sample behaviour applies to stencil accumulation and
cover, and resolve after drawing. At very small sizes, hinted font atlases
may still be more legible. Once profiling warrants it, pool static glyph
vertices in a shared VBO, or cache rasterised glyph coverage in an atlas.

An 8-bit stencil computes winding modulo 256; an extreme outline with an
actual winding of +/-256, etc., will wrap to zero. Ordinary fonts have much
smaller winding magnitudes. This implementation is for quadratic TrueType
outlines, not CFF cubic outlines, SVG glyphs or colour bitmap fonts.

## Verification status

The Odin compiler is not installed in the authoring environment, so the
Odin demo itself has not been compiled or run there. The exact embedded
GLSL sources were compiled and linked under Mesa OpenGL 4.5 core (llvmpipe),
using GLSL 330. A separate Python/ctypes EGL harness reproduced the mesh
construction and stencil/cover calls, and compared pixel-centre coverage
with a densely sampled independent winding reference. See verification.txt.
