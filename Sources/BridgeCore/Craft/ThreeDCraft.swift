extension CraftLibrary {
    static let threeDCards: [CraftCard] = [
        CraftCard(
            id: "3d-scale-topology-and-bevels",
            domain: .threeD,
            title: "3D Real-World Scale, Clean Topology & Beveled Edges",
            summary: "Model at 1 BU = 1 meter, apply scale, keep quad topology clean, and bevel every 90-degree edge (0.2–0.5mm) so surfaces catch realistic highlights.",
            apps: ["blender"],
            media: ["3d"],
            platforms: ["cinema", "web", "youtube", "instagram"],
            tags: ["3d", "scale", "topology", "bevel", "modeling", "blender"],
            priority: 1,
            body: #"""
            - **Real-World Metric Scale (`1 Blender Unit = 1 Meter`)**:
              - Cycles light falloff (inverse-square), Subsurface Scattering (SSS), depth of field, and physics all depend on real dimensions. A 15 cm bottle modeled at 15 meters will light and focus completely wrong.
              - Always **Apply Scale** (`Cmd+A` -> Scale) before adding bevels, UV unwrapping, or physics.
            - **Never Leave Razor-Sharp 90° Edges**:
              - Nothing in real manufacturing has an infinitely sharp mathematical corner. Infinitely sharp edges fail to catch specular rim highlights and immediately scream "cheap CGI".
              - Add a **Bevel Modifier** (`0.2–0.5 mm` for small products, `1–3 mm` for furniture/architecture, 1–2 segments + Weighted Normals / Shade Auto Smooth) or use the shader **Bevel** node in Cycles.
            - **Clean Geometry**: prefer quads for subdivision/deforming meshes, avoid overlapping coplanar faces (Z-fighting), ground every resting object flush on its floor/surface so nothing floats.
            """#
        ),
        CraftCard(
            id: "pbr-materials-and-textures",
            domain: .threeD,
            title: "PBR Material Standards (Principled BSDF, Albedo & Roughness)",
            summary: "Keep Base Color sRGB (dielectrics 0.05–0.80, never #000/#FFF), set Roughness/Normal/Metallic maps to Non-Color, Metallic binary (0 or 1), and vary roughness.",
            apps: ["blender"],
            media: ["3d"],
            platforms: ["cinema", "web", "youtube", "instagram"],
            tags: ["pbr", "materials", "shader", "roughness", "albedo", "blender"],
            priority: 1,
            body: #"""
            Physically Based Rendering (Blender's **Principled BSDF**) looks believable only when values obey real physics:

            - **Texture Color Spaces (Critical!)**:
              - **Base Color / Albedo**: `sRGB`.
              - **Roughness, Normal, Bump, Displacement, Metallic, AO**: **`Non-Color`**. Leaving roughness or normal maps on `sRGB` corrupts gamma math and washes out reflections.
            - **Physically Plausible Albedo Bounds**:
              - **Dielectrics** (plastic, paint, wood, fabric, stone): keep luminance within **~0.05 to 0.80** (30–70% sRGB). Never use pure `#000000` (absorbs all bounce light, kills shading) or pure `#FFFFFF` (breaks energy conservation, blows out highlights).
              - **Metals**: bright albedo values (upper ~60–95%) tint specular reflection; set **Metallic = `1.0`**. Dielectrics stay strictly **`0.0`** (only use mid-values for dust/paint/rust blends).
            - **Roughness Variation**: real objects never have uniform mirror-smooth or perfectly flat roughness. Drive Roughness with a subtle procedural Noise or grunge/fingerprint texture remapped to a tight range (e.g., `0.15–0.32` for brushed/handled plastic) to eliminate the "toy CGI" sheen.
            - **IOR**: glass `1.45–1.52`, water `1.333`, standard plastic/dielectric `1.45–1.50`.
            """#
        ),
        CraftCard(
            id: "3d-studio-lighting-and-hdri",
            domain: .threeD,
            title: "3D Studio Lighting Rigs & HDRI Environment Control",
            summary: "Use large softbox Area lights (45° Key, softer Fill, silhouette Rim) plus bounce/neg-fill cards; treat HDRIs as controlled reflection fill rather than flat washout.",
            apps: ["blender"],
            media: ["3d"],
            platforms: ["cinema", "web", "youtube", "instagram"],
            tags: ["lighting", "hdri", "studio", "3_point_lighting", "product", "blender"],
            priority: 1,
            body: #"""
            Lighting is 70% of photorealism in 3D. Delete Blender's default single point light immediately:

            - **Studio 3-Point Area Light Rig**:
              1. **Key Area Light**: large rectangle/disc softbox placed ~45° to the side and slightly above the subject. Larger emitter size creates smooth, liquid highlight gradients across curved surfaces.
              2. **Fill Area Light (or White Bounce Card)**: wider, much weaker light on the opposite side to lift shadows gently while preserving contrast.
              3. **Rim / Back Light**: positioned behind/above the subject aimed toward camera to carve a crisp bright edge separating the silhouette from the backdrop.
            - **Negative Fill (Black Flags)**: place matte dark planes just off-camera next to reflective metal/glass to create deep dark contrast lines — reflections need *dark* areas as much as bright ones!
            - **HDRI Environments**: great for realistic complex reflections and subtle fill, but rotate the HDRI (`Mapping` node Z-rotation) to place the brightest highlight intentionally, and dim World strength so your Key light still drives the primary shadows.
            """#
        ),
        CraftCard(
            id: "3d-camera-dof-and-cycles-render",
            domain: .threeD,
            title: "3D Camera Optics, AgX Color Management & Cycles Settings",
            summary: "Use 35mm sensor with 85–105mm focal length for products (50mm natural), f/4–f/8 DoF on hero branding, AgX Medium High Contrast, and 12+ glass transmission bounces.",
            apps: ["blender", "compressor", "final_cut"],
            media: ["3d", "video", "image"],
            platforms: ["cinema", "web", "youtube", "instagram"],
            tags: ["camera", "focal_length", "dof", "agx", "cycles", "render", "product", "blender"],
            priority: 1,
            body: #"""
            - **Camera Sensor & Focal Length**:
              - Keep sensor at **35mm Full Frame** (default).
              - **50mm**: natural perspective for lifestyle/environment scenes.
              - **85–105mm**: product packshot sweet spot — flattens perspective, eliminates wide-angle barrel distortion, keeps vertical lines straight.
            - **Depth of Field (DoF)**:
              - Enable DoF targeting an Empty placed on the hero label/edge.
              - Use **`f/4` to `f/8`** for crisp product readability with gentle background separation (avoid `f/1.2` blurring your own typography).
            - **Color Management (Blender 5.x)**:
              - Set View Transform to **AgX** (or ACES 1.3/2.0 for VFX pipelines) with **Medium High Contrast** look so bright speculars roll off smoothly instead of clipping to flat white.
            - **Cycles Performance & Quality**:
              - Enable **Apple Silicon Metal** (`CYCLES` + `METAL` GPU) and OpenImageDenoise.
              - For glass/liquids: set **Transmission bounces >= 12** (and Total bounces >= 12) in Light Paths so glass doesn't render black.
              - Set `scene.render.film_transparent = True` and export PNG/OpenEXR when compositing 3D elements over Final Cut Pro, Motion, or Pixelmator Pro.
            """#
        ),
        CraftCard(
            id: "bad-3d-antipatterns",
            domain: .threeD,
            title: "Bad 3D Anti-Patterns (What Makes Renders Look Like Cheap CGI)",
            summary: "Avoid sharp 90° edges, flat roughness, #000/#FFF diffuse, wide-angle product distortion, floating objects, wrong Non-Color maps, and black glass from low bounces.",
            apps: ["blender"],
            media: ["3d"],
            platforms: ["cinema", "web", "youtube", "instagram"],
            tags: ["anti_patterns", "bad_3d", "3d", "pbr", "lighting", "blender", "quality"],
            priority: 1,
            body: #"""
            Audit every 3D scene before final render against these classic CGI giveaways:

            1. **Un-beveled 90° Edges**: razor-sharp corners catch zero specular highlights and instantly look synthetic.
            2. **Uniform Zero-Variation Roughness**: makes every surface look like sterile plastic. Add subtle micro-variation.
            3. **Pure `#000000` or `#FFFFFF` Diffuse**: breaks physical energy conservation and destroys shadow/highlight detail.
            4. **Wrong Color Space on Data Maps**: leaving Normal/Roughness/Metallic textures on `sRGB` instead of `Non-Color`.
            5. **Wide-Angle (24–28mm) Product Distortion**: makes bottles, electronics, and boxes look warped and toy-like. Switch to `85–105mm`.
            6. **Floating Objects**: even a 1mm gap above the table breaks realism — align contact shadows flush to the surface.
            7. **Single Default Point Light / Flat HDRI Wash**: produces harsh amateur shadows or zero dimensional contrast.
            8. **Black Glass / Fireflies**: caused by too few Transmission bounces (< 8) or undersampled glossy caustics without denoising.
            """#
        ),
    ]
}
