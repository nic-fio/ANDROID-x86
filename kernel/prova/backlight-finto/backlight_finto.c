// SPDX-License-Identifier: GPL-2.0
/*
 * Retroilluminazione FINTA per le prove in QEMU (grafica/prove/prova-retroilluminazione.sh).
 *
 * Una macchina virtuale non ha nessuna retroilluminazione: drm_hwcomposer non dichiara la capacita'
 * di regolare la luminosita' e il difetto del Chuwi (scrittura di /sys/class/backlight/<nome>/brightness
 * rifiutata con EACCES, SurfaceFlinger che scarta ogni fotogramma con BAD_PARAMETER) non si puo'
 * riprodurre. Questo modulo registra una retroilluminazione di classe "backlight" come quella di
 * i915 (0-960, scala non lineare) senza alcun hardware dietro: i file in sysfs sono quelli veri, con
 * gli stessi permessi iniziali (root, 0644), e ueventd li tratta come quelli di un pannello vero.
 * Si compila contro il kernel nostro (copia minima di kernel/out, vedere lo script di prova) con il
 * Makefile qui accanto; non entra mai nell'immagine.
 */
#include <linux/backlight.h>
#include <linux/err.h>
#include <linux/module.h>

static struct backlight_device *bd;

static int finto_update_status(struct backlight_device *b)
{
	pr_info("backlight_finto: luminosita' %d, bl_power %d\n", backlight_get_brightness(b), b->props.power);
	return 0;
}

static int finto_get_brightness(struct backlight_device *b)
{
	return b->props.brightness;
}

static const struct backlight_ops finto_ops = {
	.options = BL_CORE_SUSPENDRESUME,
	.update_status = finto_update_status,
	.get_brightness = finto_get_brightness,
};

static int __init finto_init(void)
{
	struct backlight_properties props = {
		.type = BACKLIGHT_RAW,
		.max_brightness = 960,
		.brightness = 480,
		.scale = BACKLIGHT_SCALE_NON_LINEAR,
	};

	bd = backlight_device_register("finta_backlight", NULL, NULL, &finto_ops, &props);
	return PTR_ERR_OR_ZERO(bd);
}

static void __exit finto_exit(void)
{
	backlight_device_unregister(bd);
}

module_init(finto_init);
module_exit(finto_exit);
MODULE_DESCRIPTION("Retroilluminazione finta per le prove in QEMU (CHUWI-ANDROID)");
MODULE_LICENSE("GPL");
