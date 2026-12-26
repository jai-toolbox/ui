#scope_module
#import "Basic";
UI :: #import "tbx/ui";
Font :: #import "tbx/font";
Rendering :: #import "tbx/engine/renderer";

#if Rendering.RENDERER == .OPENGL {
    #import "GL";
    #import "Math";
    #import "tbx/opengl";
    #load "opengl/glyph_atlas.jai";
    #load "opengl/renderer.jai";
} else #if Rendering.RENDERER == .VULKAN {
    VK :: #import "tbx/vulkan";
    #load "vulkan/glyph_atlas.jai";
    #load "vulkan/renderer.jai";
} else #if Rendering.RENDERER == .WEBGL {
    #load "webgl/glyph_atlas.jai";
    #load "webgl/renderer.jai";
} else {
    #assert(false);
}
