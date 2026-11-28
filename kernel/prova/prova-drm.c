/*
 * Prova a mano del percorso grafico di AOSP su un nodo DRM (binario 1-D): quello che fanno
 * minigbm (alloca un dumb buffer sul nodo di rendering) e drm_hwcomposer (importa il buffer nel
 * nodo "card" e ne fa un framebuffer). Si lancia nel guest, da root: prova-drm [formato-fourcc]
 * Stampa il risultato di ogni passo con errno; uscita 0 se tutti i passi riescono.
 * Compilare in statico: gcc -static -O2 -o prova-drm prova-drm.c
 */
#include <errno.h>
#include <fcntl.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/ioctl.h>
#include <unistd.h>

#include <drm/drm.h>
#include <drm/drm_fourcc.h>
#include <drm/drm_mode.h>

static int passo(const char *nome, int r)
{
	printf("%-34s %s\n", nome, r < 0 ? strerror(errno) : "ok");
	return r;
}

int main(int argc, char **argv)
{
	unsigned int formato = DRM_FORMAT_XBGR8888;
	struct drm_mode_create_dumb cd = { .width = 1280, .height = 800, .bpp = 32 };
	struct drm_prime_handle ph = { 0 };
	struct drm_mode_fb_cmd2 fb = { 0 };
	int render, card, r, falliti = 0;

	if (argc > 1 && strlen(argv[1]) == 4)
		formato = fourcc_code(argv[1][0], argv[1][1], argv[1][2], argv[1][3]);
	render = open("/dev/dri/renderD128", O_RDWR | O_CLOEXEC);
	card = open("/dev/dri/card0", O_RDWR | O_CLOEXEC);
	if (render < 0 || card < 0) {
		printf("open: render=%d card=%d (%s)\n", render, card, strerror(errno));
		return 2;
	}
	falliti += passo("CREATE_DUMB su renderD128", r = ioctl(render, DRM_IOCTL_MODE_CREATE_DUMB, &cd)) < 0;
	if (r < 0)
		return 1;
	printf("  handle %u pitch %u size %llu\n", cd.handle, cd.pitch, (unsigned long long)cd.size);
	ph.handle = cd.handle;
	ph.flags = DRM_CLOEXEC | DRM_RDWR;
	falliti += passo("PRIME_HANDLE_TO_FD (render)", r = ioctl(render, DRM_IOCTL_PRIME_HANDLE_TO_FD, &ph)) < 0;
	if (r < 0)
		return 1;
	{
		struct drm_prime_handle in = { .fd = ph.fd };

		falliti += passo("PRIME_FD_TO_HANDLE (card0)", r = ioctl(card, DRM_IOCTL_PRIME_FD_TO_HANDLE, &in)) < 0;
		if (r < 0)
			return 1;
		printf("  handle importato %u\n", in.handle);
		fb.width = cd.width;
		fb.height = cd.height;
		fb.pixel_format = formato;
		fb.handles[0] = in.handle;
		fb.pitches[0] = cd.pitch;
	}
	falliti += passo("ADDFB2 su card0", ioctl(card, DRM_IOCTL_MODE_ADDFB2, &fb)) < 0;
	printf("formato %.4s: %s\n", (char *)&formato, falliti ? "NO" : "OK");
	return falliti ? 1 : 0;
}
