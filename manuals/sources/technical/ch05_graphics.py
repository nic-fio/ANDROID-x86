"""Chapter 5 — Graphics.

What it covers: the chain from the kernel's DRM drivers to the screen; Mesa's Vulkan drivers built outside the
AOSP tree; the boot-time chooser that picks the screen card and the driver; Vulkan, ANGLE and the software
fallback and the product properties that wire them; the graphics SELinux policy; the five patches to AOSP's
graphics components; the tests, including the AMD RX 6800 bench; the known limits.

Sources in the repository: grafica/LEGGIMI.md, grafica/compila-mesa.sh, grafica/scelta/ (gpu_scelta.c,
chuwi-gpu-scelta.rc, Android.bp), grafica/frammento-prodotto.mk, grafica/frammento-board.mk,
grafica/sepolicy/, grafica/prove/, device/grafica-software.mk, patch-aosp/grafica/ (0001-0005),
patch-aosp/applica-patch.sh, versioni (the Mesa commit), PROBLEMI.md (GRA family).
"""
from build import (arrow, box, c, code, diamond, fig, flow, note, p, path, rif, sysf, table, term, text, tip, ui, warn, zone)

CHAIN = fig(
    box(10, 10, 160, 50, "Kernel DRM", "i915 · xe · amdgpu · nouveau", "dark", 12)
    + box(10, 70, 160, 50, "Base screens", "virtio-gpu · bochs · simpledrm", "dark", 12)
    + box(210, 10, 190, 50, "Vulkan driver (HAL)", "ANV · RADV · NVK · SwiftShader", "navy", 12)
    + box(210, 70, 190, 50, "Chooser", "reads /sys/class/drm, sets properties", "navy", 12)
    + box(440, 10, 170, 50, "Vulkan loader", "ro.hardware.vulkan", "blue", 12)
    + box(440, 70, 170, 50, "ANGLE", "OpenGL ES on Vulkan", "blue", 12)
    + box(650, 10, 240, 50, "HWUI and RenderEngine", "Skia on GL (skiagl)", "blue", 12)
    + box(650, 70, 115, 50, "minigbm", "gralloc", "light", 12)
    + box(775, 70, 115, 50, "drm_hwcomposer", "HWC3 → KMS", "light", 12)
    + arrow(172, 35, 208, 35) + arrow(402, 35, 438, 35) + arrow(525, 62, 525, 68, "#475569")
    + arrow(612, 35, 648, 35) + arrow(725, 62, 710, 68, "#475569") + arrow(767, 95, 773, 95)
    + arrow(172, 95, 208, 95, "#475569", True),
    900, 130, "«FIG» — The graphics chain: the chooser feeds the Vulkan loader; ANGLE sits between Skia and Vulkan; minigbm and drm_hwcomposer take the buffers to the display")

CHOICE = fig(
    box(10, 30, 150, 54, "Cards in /sys/class/drm", "wait up to 10 s for a stable set", "navy", 12)
    + box(190, 30, 170, 54, "Screen card", "connected > our vendor > boot_vga > lowest cardN", "blue", 11.5)
    + box(390, 30, 160, 54, "Driver of its vendor", "Intel · AMD · Nvidia", "blue", 12)
    + diamond(655, 57, 150, 80, "works in a child?")
    + box(750, 8, 140, 44, "vulkan.<vendor>", "properties set", "green", 12)
    + box(750, 100, 140, 44, "pastel (software)", "reason in .motivo", "amber", 12)
    + arrow(160, 57, 188, 57) + arrow(362, 57, 388, 57) + arrow(552, 57, 578, 57)
    + arrow(715, 35, 748, 30, "#0050C0", False, "yes", 735, 22) + arrow(715, 80, 748, 118, "#B45309", False, "no", 742, 110)
    + text(450, 130, "Also: no vendor driver (virtio-gpu, simpledrm, unknown card) → pastel at once", 11.5),
    900, 160, "«FIG» — The chooser's decision: the card first, then the driver, then a check that the driver really runs")

S1 = p("Graphics is the layer where a generic image is most at risk, because the hardware differs most and the stack is deep. The project's answer is the standard Android Vulkan-and-ANGLE stack "
       "with Mesa's open drivers, one small service that decides at boot which driver to use, and a software renderer that is always there when the real driver does not work.", lead=True) + CHAIN + \
    table(["Layer", "What the project uses", "Where it comes from"], [
        ["Kernel driver", "i915 and xe (Intel), amdgpu, nouveau, virtio-gpu, and the base-screen drivers simpledrm and bochs; all but the base ones are modules", rif("The kernel")],
        ["Vulkan driver", "ANV (Intel), RADV (AMD), NVK (Nvidia, never tried) from Mesa; SwiftShader as <code>vulkan.pastel</code> for the software fallback", "Mesa built by " + c("grafica/compila-mesa.sh") + "; SwiftShader from AOSP"],
        ["Vulkan loader", "AOSP's loader, driver chosen by " + sysf("ro.hardware.vulkan"), "AOSP"],
        ["OpenGL ES", "ANGLE as the system OpenGL ES (" + sysf("ro.hardware.egl") + " is <code>angle</code>), on top of Vulkan", "AOSP (" + sysf("angle_default.mk") + ")"],
        ["UI drawing", "HWUI and RenderEngine with Skia on GL (" + sysf("debug.hwui.renderer skiagl") + ", " + sysf("debug.renderengine.backend skiaglthreaded") + ")", "Set by " + c("grafica/scelta/chuwi-gpu-scelta.rc")],
        ["Buffers", "minigbm: gralloc (AIDL allocator, stable-C mapper) and the legacy " + sysf("gralloc.minigbm") + " that the Mesa drivers query for buffer information", "AOSP " + sysf("external/minigbm") + " with three patches"],
        ["Display", "drm_hwcomposer, HWC3, delivered as an APEX (" + sysf("com.android.hardware.graphics.composer.drm_hwcomposer") + ")", "AOSP " + sysf("external/drm_hwcomposer") + " with two patches"],
    ], "«TAB» — The graphics layers and their origin") + \
    note("There is no vendor graphics HAL in the sense of a closed driver. The only code that is the project's own is the chooser, the glue in the makefiles, the SELinux rules, the five patches and the Mesa build script.", "What is ours.")

S2 = p("Mesa is not built by the AOSP build. AOSP carries a copy of Mesa (" + sysf("external/mesa3d") + ") with no Soong files for the Vulkan drivers, so the project cross-compiles ANV, RADV and NVK itself with "
       "Meson, using the compiler and Rust toolchain that already sit in the AOSP tree, and drops the results in the repository folder as prebuilt libraries that Soong then packages.", lead=True) + \
    table(["Item", "Value"], [
        ["Source", "AOSP's " + sysf("external/mesa3d") + ", version 26.1.0-devel, commit " + c("875160ed32cc5bc32777fa04870a0a57ed38c987") + " (24 March 2026), recorded in " + c("versioni")],
        ["Compiler", "AOSP's clang (r584948) and Rust 1.93.1, cross-compiling to " + sysf("x86_64-linux-android") + "; host tools Meson 1.12.1, Mako 1.4.3, PyYAML 6.0.4, packaging 26.4, MarkupSafe 3.0.4 (all pinned in the script)"],
        ["LLVM", "19.1.7 from Debian packages that the script extracts with <code>apt-get download</code> (no install, no sudo). <b>Not pinned</b>: a rebuild a year later may find another minor version"],
        ["Drivers", "<code>--driver intel,amd,nouveau</code> by default; without <code>nouveau</code> Rust is not needed"],
        ["Output", sysf("grafica/prebuilt/") + ": " + sysf("x86_64/vulkan.<name>.so") + ", an " + sysf("Android.bp") + " and a " + sysf("pacchetti.mk") + "; not in git"],
        ["Jobs", "8 at most (the build machine has to stay usable)"],
    ], "«TAB» — How Mesa is built") + \
    table(["Stage", "What it does"], [
        ["1  tools", "Meson, Mako, PyYAML by pip and the Debian packages (LLVM 19, libclc, SPIR-V tools, bindgen, cbindgen, patchelf) extracted into a work folder"],
        ["2  sysroot", "An NDK-style sysroot assembled from the AOSP build products (headers, stub libraries, start files) and the static libc++ of the AOSP clang. Needs " + sysf("m ndk") + " to have run first"],
        ["3  sources", "A copy of " + sysf("external/mesa3d") + "; the AOSP tree is not touched"],
        ["4  native", "<code>mesa_clc</code> and <code>vtn_bindgen2</code> for the build machine, which ANV and NVK need during the build"],
        ["5  configure", "Meson cross file; options include <code>-Dplatforms=android</code>, <code>-Dandroid-stub=true</code>, <code>-Dllvm=disabled</code> for the target"],
        ["6  build", "<code>ninja</code> at low priority"],
        ["7  install", "Strip, then <code>patchelf</code> sets the SONAME and name to <code>vulkan.&lt;name&gt;.so</code> and removes the run path"],
        ["8  verify", "SONAME, no RUNPATH, the HAL symbol <code>HMI</code> present, only libraries that exist on Android in <code>NEEDED</code>"],
    ], "«TAB» — The eight stages of compila-mesa.sh") + \
    term("$ bash grafica/compila-mesa.sh              # normal, with cache, 8 jobs\n"
         "$ bash grafica/compila-mesa.sh --da-zero    # no cache, fresh work folder (used by the rebuild)\n"
         "$ bash grafica/compila-mesa.sh --verifica   # only check the installed products\n"
         "$ bash grafica/compila-mesa.sh --stato", "Building the Vulkan drivers") + \
    warn("The script fails if the AOSP tree has not been built far enough for <code>m ndk</code>. In a rebuild from nothing, " + sysf("m ndk") + " (and a few start-up objects of the C library for the vendor variant that "
         "<code>m ndk</code> alone does not make) come before Mesa (" + rif("Rebuilding from scratch") + ").", "Order matters.") + \
    p("<b>Why not the AOSP Mesa modules?</b> in AOSP's copy only the software driver (lavapipe) and the virtualised one (gfxstream) have Soong modules; ANV, RADV and NVK are in the tree but have none, nor do the libraries they need (GRA-12). And "
      "Android's loader loads exactly one driver, named by a property (GRA-13). The library name scheme <code>vulkan.&lt;name&gt;.so</code> is the one the Android loader reads through the property.")

S3 = p("A single image has to find the right Vulkan driver on a machine it has never seen. The service <code>chuwi-gpu-scelta</code> (C, " + c("grafica/scelta/gpu_scelta.c") + ") runs once on <code>init</code>, reads "
       "what the kernel found, and sets properties; init's rules copy them into the properties the rest of Android reads.", lead=True) + CHOICE + \
    table(["Rule", "Detail"], [
        ["Wait", "Up to 10 s for the list of DRM cards to be present and unchanged for 1 s. The cards appear in sysfs before ueventd has made their <code>/dev/dri</code> nodes, so afterwards the service waits up to another 10 s for the card node and the render node"],
        ["Choose the card", "In this order: one with a connected connector; one whose vendor has a driver of ours (Intel 0x8086, AMD 0x1002, Nvidia 0x10de, PCI class display); the one that is <code>boot_vga</code>; the lowest <code>cardN</code>. No list of models is involved"],
        ["Choose the driver", "That of the card's vendor: <code>intel</code>, <code>radeon</code> or <code>nouveau</code>. A card with no driver of ours (virtio-gpu, a base screen, an unknown vendor) gets <code>pastel</code>"],
        ["Verify", "A child process loads <code>vulkan.&lt;name&gt;.so</code> from the vendor library folder as a HAL, creates a Vulkan instance and lists the physical devices; it must find one of the expected vendor. The child is isolated and has an 8 s limit, so a driver that hangs or crashes does not take the service down. Up to three tries, 0.7 s apart, for failures that may be transient"],
        ["Fall back", "If the verification fails, <code>pastel</code> (SwiftShader) is used and the reason is written to a property. A real card on the software path sets a <i>degraded</i> flag and an error line in the log, so that nobody mistakes it for the real thing. Software forced by the user does not count as degraded"],
        ["No DRM at all", "If no card exists, the service says so; the init rule loads the <code>vkms</code> module (a virtual display) and runs the service again with <code>--ripasso</code>. Without any display device the software renderer would have nowhere to draw"],
        ["Override", c("androidboot.hardware.vulkan=<intel|radeon|nouveau|pastel>") + " on the kernel command line forces the driver; the check still applies to it"],
    ], "«TAB» — How chuwi-gpu-scelta decides") + \
    table(["Property", "Meaning"], [
        [sysf("vendor.chuwi.gpu.vulkan"), "Chosen driver; init copies it to " + sysf("ro.hardware.vulkan")],
        [sysf("vendor.chuwi.gpu.card"), "The chosen DRM card; init copies it to " + sysf("vendor.hwc.drm.device") + ", read by the composer and by minigbm"],
        [sysf("vendor.chuwi.gpu.motivo"), "Why the software fallback was chosen, in words"],
        [sysf("vendor.chuwi.gpu.cpuvulkan"), "Version for " + sysf("ro.cpuvulkan.version") + ": 4206592 for the software driver"],
        [sysf("vendor.chuwi.gpu.fence_inaffidabile"), "<code>true</code> on the software path only; init turns it into the two properties that make SurfaceFlinger and the composer distrust present fences"],
        [sysf("vendor.chuwi.gpu.sfocatura"), "1 with a real driver, 0 on the software path; init copies it to " + sysf("ro.surface_flinger.supports_background_blur")],
        [sysf("vendor.chuwi.gpu.degradata") + ", " + sysf("pronto") + ", " + sysf("senza_drm") + ", " + sysf("nodi") + ", " + sysf("tentativi"), "State of the service: degraded run, finished, no DRM device, the state of the nodes, the number of tries"],
    ], "«TAB» — The chooser's properties") + \
    p("The service is deliberately strict about being generic: it does not read model names, DMI strings or a table of device ids. A card of a known vendor that is too old for Mesa simply fails the verification and "
      "falls to the software path, which is the case the chooser was designed for.") + \
    note("<code>vendor.chuwi.gpu.card</code> reaches minigbm through the property and patch 0004: without it, on a machine with an integrated and a discrete GPU, the allocator could open the first render node it finds while the "
         "display is on another card, and buffers would be allocated on one card and drawn on another (" + rif("The five patches to the graphics components") + ").", "Why the card is exported too.")

S4 = p("The product states a deliberately modest graphics level: what the software path guarantees, so that apps never find a promise that only some machines keep. The wiring is done by makefile and by the init rules of the chooser.",
       lead=True) + \
    table(["Item", "Value", "Why"], [
        ["Vulkan level and version", "Level 1, version 1.3, compute 0 (the three <code>android.hardware.vulkan.*</code> feature files)", "What SwiftShader supports; the real drivers do more, the declaration is the floor"],
        [sysf("ro.opengles.version"), "196609 (OpenGL ES 3.1)", "As the SwiftShader mode of the Cuttlefish reference device"],
        ["Display features", "HDR, wide colour, colour management and protected content are off (" + sysf("ro.surface_flinger.*") + ")", "No Widevine, no colour-managed pipeline"],
        [sysf("PRODUCT_REQUIRES_INSECURE_EXECMEM_FOR_SWIFTSHADER"), "true", "SwiftShader generates machine code at run time and needs anonymous executable memory"],
        [sysf("service.sf.prime_shader_cache"), "0", "No shader pre-warming at boot"],
        ["Soong configuration", c("$(call soong_config_set,minigbm,platform,x86)"), "Selects the backend set of the patched minigbm (patch 0001)"],
        [sysf("debug.angle.feature_overrides_disabled"), "<code>supportsSwapchainMaintenance1</code>", "Workaround: Android's loader announces a swapchain extension that makes ANGLE defer the memory binding of its swapchain images; only ANV can handle that, and RADV crashed with a null pointer in <code>vkBindImageMemory2</code>. Switching the feature off costs a little efficiency (GRA-15)"],
    ], "«TAB» — The graphics settings of the product") + \
    p("<b>Software rendering.</b> The fallback is not an afterthought: " + c("device/grafica-software.mk") + " and the chooser together give an image that draws everything on the CPU with SwiftShader, with ANGLE as the "
      "OpenGL ES layer, on any display device the kernel provides. It is slow, and not guaranteed to be fast enough on every combination of machine and screen size (GRA-17); the home screen and the apps start. "
      "On a card with a real driver, software is used only if the verification fails or if the user forces it with the command line.") + \
    warn("With software forced on a discrete card the system interface was seen to stop responding once (GRA-03); this is an open item.", "Known sharp edge.")

S5 = p("The graphics SELinux policy is in " + c("grafica/sepolicy/") + " and is collected into the vendor policy by the fragment mechanism (" + rif("Components and fragments") + "). It follows one rule: each service gets only the paths it reads.",
       lead=True) + \
    table(["File", "Content"], [
        [c("grafica/sepolicy/chuwi_gpu_scelta.te"), "The chooser's own domain: read the DRM and PCI sysfs files, load a Vulkan HAL from the vendor library folder in a child, write its properties"],
        [c("grafica/sepolicy/hal_graphics.te"), "The allocator and composer: access to the card and render nodes, to the new sysfs labels and the property that names the card"],
        [c("grafica/sepolicy/file_contexts"), "Labels for the chooser binary and the driver libraries"],
        [c("grafica/sepolicy/genfs_contexts"), "Labels for the sysfs paths of the GPU: types such as " + sysf("sysfs_gpu") + " and " + sysf("sysfs_backlight")],
        [c("grafica/sepolicy/property_contexts"), "Types for the " + sysf("vendor.chuwi.gpu.*") + " properties, such as " + sysf("vendor_chuwi_gpu_prop")],
        [c("grafica/sepolicy/vendor_init.te"), "What init may set for the chooser's output"],
    ], "«TAB» — The files of the graphics policy") + \
    p("Until version 6.1 of the plan the service itself relabelled the sysfs files it needs, which required it to have <code>relabelfrom</code> on all sysfs and the <code>CAP_FOWNER</code> capability. That was removed: ueventd now "
      "labels the files when a device appears, using the regular expressions of " + c("grafica/sepolicy/file_contexts") + ". The cost is that the expression cannot tell a GPU's PCI device from another PCI device, so all PCI "
      "device attribute files carry the graphics label; this was accepted because those files are read-only data that GPU libraries read.") + \
    note("The policy is enforcing from the first boot of the delivered image. The policy was brought to enforcing by running permissive, collecting the unique denials with " + c("grafica/prove/avc-unici.py") + " and turning each into a precise rule: "
         "anything wider than a specific path is a defect.", "How it was written.")

S6 = p("Five patches change AOSP's graphics components. They are small, each starts with a text that explains why, and they are applied by " + c("patch-aosp/applica-patch.sh") + " (" + rif("Changes to AOSP") + " describes the mechanism). "
       "The list is repeated here because the graphics only works with all five.", lead=True) + \
    table(["Patch", "Component", "What it changes and why"], [
        [c("patch-aosp/grafica/0001-minigbm-piattaforma-x86.patch"), sysf("external/minigbm"), "Adds the value <code>x86</code> for the Soong variable <code>minigbm.platform</code>. The stock values give either no native backend or Intel only; the project needs i915 and xe together with the linear backends"],
        [c("patch-aosp/grafica/0002-minigbm-backend-lineari-amdgpu-schermo-di-base.patch"), sysf("external/minigbm"), "Linear-buffer backends for amdgpu (RADV does not need tiling) and for the base screens (simpledrm, bochs); buffers that the CPU reads on amdgpu are placed in cacheable GTT"],
        [c("patch-aosp/grafica/0003-drm_hwcomposer-piano-primario-senza-alfa.patch"), sysf("external/drm_hwcomposer"), "Where the primary plane has no alpha format (virtio-gpu, bochs, simpledrm) the client target is copied to an XRGB8888 buffer; SurfaceFlinger composes in RGBA and Skia cannot import other formats"],
        [c("patch-aosp/grafica/0004-minigbm-nodo-della-scheda-scelta.patch"), sysf("external/minigbm"), "The allocator opens the node of the card in " + sysf("vendor.chuwi.gpu.card") + " instead of the first render node found"],
        [c("patch-aosp/grafica/0005-drm_hwcomposer-retroilluminazione-non-blocca.patch"), sysf("external/drm_hwcomposer"), "An error writing the backlight no longer fails the frame. On the tablet the file belonged to root and the composer (user <code>system</code>) got EACCES, and every error aborted the presentation (35 times, then the image froze)"],
    ], "«TAB» — The five patches to the graphics components of AOSP") + \
    term("$ bash patch-aosp/applica-patch.sh --stato      # which patches are applied\n"
         "$ bash patch-aosp/applica-patch.sh --verifica   # check that the tree matches the patched state\n"
         "$ bash patch-aosp/applica-patch.sh --componente grafica", "Handling the patches") + \
    p("The script is idempotent, applies with <code>patch -p1 -F0</code> (no fuzz), and can list, check and remove. Because the AOSP tree is not under the project's control, a patch that no longer applies after a tree update "
      "is where a re-synchronisation to a new AOSP release begins.")

S7 = p("Four kinds of test cover the graphics, from the chooser as pure logic to a real graphics card. Each one prints a final line of the form <code>NAME: SI</code> or <code>NAME: NO (reason)</code>.", lead=True) + \
    table(["Test", "What it does", "Cases"], [
        [c("grafica/prove/prova-scelta.sh"), "Runs the chooser on fake <code>sysfs</code> trees with a fake Vulkan driver (" + c("grafica/prove/driver-finto.c") + ") and checks the properties it sets and the label expressions (" + c("grafica/prove/etichette-prova.py") + ")", "65"],
        [c("grafica/prove/prova-grafica-qemu.sh"), "Boots the image in QEMU with different graphics devices (virtio, std, a forced driver, none, vmware…) and checks the driver chosen, that the launcher stays up, no crash or not-responding dialog, a non-black screenshot and no unexpected denials", "several"],
        [c("grafica/prove/prova-retroilluminazione.sh"), "Loads the fake backlight module (" + c("kernel/prova/backlight-finto/") + ") and checks that brightness changes reach the file", "1"],
        [c("grafica/prove/prova-banco-intel.sh"), "The Intel UHD 770 of the build machine is passed through to a virtual machine; checks the real Intel driver, ANV, in a controlled setting", "bench"],
        [c("grafica/prove/prova-scheda-vera.sh"), "The AMD RX 6800 is passed through to a virtual machine, with the helpers " + c("script/prove/scheda-vera-prepara.sh") + " and " + c("script/prove/scheda-vera-avvia.sh")
         + "; the card is returned to the host afterwards. The final line is " + c("SCHEDA VERA: SI"), "bench"],
    ], "«TAB» — The graphics tests") + \
    p("<b>The two benches.</b> The tablet is the reference device, but a tablet is a poor place to iterate. The build machine has an Intel UHD 770 and an AMD RX 6800; either can be handed to a virtual machine with KVM "
      "(VFIO passthrough), which exercises the real ANV or RADV driver on the real silicon with a normal debugging workflow. The RX 6800 is the bench for AMD: RADV on a modern discrete card works, "
      "and it is where the null pointer in the swapchain path (GRA-15) was found and worked around.") + \
    warn("Before starting a bench run, the machine's other users must be asked: the card is taken from the host while the virtual machine runs, and a run on the machine's own display card will black it out. The "
         "preparation script refuses a card that drives a screen of the system or that a process or another virtual machine already uses, unless told otherwise.", "Passthrough takes the card away.")

S8 = p("The table lists what is known not to work or is not proven. The codes are the catalogue's; a cell that says <i>open</i> means the catalogue lists the item as open.", lead=True) + \
    table(["Item", "State", "Notes"], [
        ["Nvidia with NVK", "Built, never tried (GRA-01)", "No Nvidia hardware was available for tests; the chooser will select it for an Nvidia card and fall back to software if it fails"],
        ["VMware graphics (vmwgfx)", "Does not reach the home screen (GRA-02)", "Only seen in a virtual machine"],
        ["Software forced on an RX 6800", "An ANR of the system interface (GRA-03)", "Seen once at boot with software forced at 1920×1080 on this card in enforcing mode; not reproduced without the card; open"],
        ["Occasional test failures", "Open (GRA-04, GRA-05)", "A black screenshot once under load in the virtio test, and an empty screen-recording file once in the simpledrm test; neither reproduced"],
        ["Background blur with a real card", "To be verified (GRA-08)", "No defect seen; the value is 1 with a driver and has not been checked beyond that"],
        ["Public proof of ANV and RADV on Android 17", "None (GRA-10)", "No other project has published a result; the project's own tests are the evidence"],
        ["Mesa has no Android.bp for the hardware drivers", "Known (GRA-12)", "Why the script exists"],
        ["The loader loads one driver", "Known (GRA-13)", "Hence the chooser rather than a list of drivers"],
        ["Drivers too old for Mesa", "By design falls to software (GRA-17)", "No model list: a failing verification is enough"],
    ], "«TAB» — Known limits of the graphics") + \
    note("<b>Not verified:</b> a card from a vendor other than Intel and AMD; Meteor Lake graphics beyond the Hi10 Max; a display connected by a dock; hot-plugging of the display. These work, if at all, by the same code as the verified cases.", "What was not tried.")

CHAPTER = ("Graphics", [
    ("The graphics chain from kernel to screen", S1),
    ("Mesa built outside AOSP", S2),
    ("Choosing the graphics driver at boot", S3),
    ("Vulkan, ANGLE and software rendering", S4),
    ("The graphics SELinux policy", S5),
    ("The five patches to the graphics components", S6),
    ("Graphics tests and the two hardware benches", S7),
    ("Known limits of the graphics", S8),
])
