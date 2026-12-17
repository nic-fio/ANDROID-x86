"""User Manual, chapter 7 — glossary of the words used in this manual."""
from build import dl

CHAPTER = ("Glossary", [
    ("Words used in this manual", dl([
        ("adb", "Android's debugging bridge, a connection from a computer used by developers. It is closed in the "
                "image you receive."),
        ("Android 17", "The version of Android on which AOSP Live is built."),
        ("AOSP", "Android Open Source Project: the open-source core of Android, published by Google, without Google's "
                 "apps and services. AOSP Live is built from it and from nothing else."),
        ("AOSP INSTALLER", "The app, present only in the live system, that writes AOSP Live to a disk of the computer. Its "
                           "name is the same in every language."),
        ("APK", "An Android app in a single file. This system has no store: apps are installed from APK files."),
        ("ARM", "A family of processors used in most phones. Apps built only for ARM do not run on the x86_64 computers "
                "that AOSP Live is made for."),
        ("Boot list", "The short list of start-up choices shown after the firmware: AOSP Live (the default, which starts by "
                      "itself after 5 seconds) and Install AOSP Live."),
        ("Bluetooth", "Short-range wireless link used here for keyboards, mice and headphones."),
        ("Checksum", "A short number computed from a file, used to be sure that a copy is identical to the original. See sha256."),
        ("Convertible (2-in-1)", "A laptop whose keyboard can be folded behind the screen so that it works like a tablet."),
        ("Default", "The setting that is used when you have not chosen anything."),
        ("DSP", "A chip that processes sound. On some recent laptops the audio goes through one, and this system does not "
                "know how to configure it."),
        ("exFAT, FAT32", "File systems that Windows, Linux and Android all read. They are the only ones that the file manager "
                         "of AOSP Live opens on a USB stick."),
        ("Files", "The file manager of the system, which also shows the Download folder and USB sticks."),
        ("Firefox", "The web browser of AOSP Live, in Mozilla's official build."),
        ("Firmware (of the computer)", "The program built into the computer that starts it before any system. Its settings "
                                       "contain the boot order and Secure Boot. Also the name of the small programs that chips "
                                       "(Wi-Fi, Bluetooth) need to work."),
        ("GitHub", "The web site where the project is published and where you open an issue to ask for help."),
        ("Home screen", "The first screen with the wallpaper. In AOSP Live it has no icon on it; the apps are in the list that "
                        "opens when you swipe up."),
        ("Image", "A file that is a complete copy of a disk. <code>AOSP-17-V1.0.img</code> is the image of AOSP Live; writing it "
                  "to a USB stick makes the stick bootable."),
        ("Installed system", "AOSP Live written to a disk: it keeps data, apps and settings after power off."),
        ("Issue", "A report opened on GitHub to describe a problem or ask a question."),
        ("Live system", "A system that starts from a USB stick and works in memory, without touching the computer's disk. What "
                        "you do is lost at power off."),
        ("MJPEG", "A video format that most USB webcams send. AOSP Live uses only webcams that send it."),
        ("Quick settings", "The tiles (Wi-Fi, Bluetooth, rotation, screen record) that appear when you swipe down from the top "
                           "of the screen."),
        ("RAM", "The working memory of the computer. At the start the live system is copied there if it has room, after "
                "which the stick can be removed."),
        ("Rotation, automatic", "The screen turning when you turn the tablet. It starts on only on machines whose sensor is known."),
        ("Secure Boot", "A firmware feature that starts only systems signed by a known maker. AOSP Live is not signed for it, so it "
                        "must be switched off."),
        ("sha256", "The usual way to compute a checksum, a 64-character number. You compare the one of your file with the one that "
                   "is published."),
        ("Software graphics", "Drawing the screen with the processor instead of the graphics card. Slower, but it works almost "
                              "everywhere."),
        ("Stick", "A USB memory key. The AOSP Live image is written to one, and the computer starts from it."),
        ("UEFI", "The modern kind of computer firmware. AOSP Live needs it; it does not start on the old BIOS kind."),
        ("USB-C", "The small oval USB connector of recent computers and tablets; headsets with this plug work like any USB "
                  "headset."),
        ("Vulkan", "A graphics interface. The system uses the Vulkan driver of the graphics card when there is one."),
        ("WebView", "The component that other apps use to show web pages inside themselves. In AOSP Live it is built from the "
                    "Chromium sources."),
        ("Widevine", "The copy-protection component used by streaming services such as Netflix. It is not in AOSP Live."),
        ("x86_64", "The kind of processor of most PCs and some tablets (Intel and AMD, 64-bit). The only one that AOSP Live "
                   "supports."),
    ], cls="gloss")),
])
