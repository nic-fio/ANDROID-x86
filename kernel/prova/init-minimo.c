/*
 * init minimo per kernel/prova-kernel-qemu.sh (binario 1-D, gate di binario 1.2).
 * Compilato in statico, sta da solo in un initramfs. Dimostra che il kernel, senza alcun modulo
 * caricato, trova il disco e monta una radice ext4:
 *  - monta /proc, /sys, /dev (devtmpfs) e porta i messaggi sulla console seriale;
 *  - aspetta (al massimo 30 s) uno dei dispositivi elencati in prova.radice=<a>,<b>,... sulla riga
 *    di comando del kernel e prova a montarlo come ext4 in sola lettura;
 *  - se trova il file /CHUWI-MARKER stampa "ROOT-OK <dispositivo> <contenuto del marcatore>";
 *  - con prova.vendor=<dispositivo> e prova.moduli=<a.ko>,<b.ko> (prova del firmware): monta il
 *    dispositivo in /vendor, carica a mano quei moduli da /vendor/lib/modules, accende l'interfaccia
 *    di rete del driver e100 (che chiede il microcodice e100/d101s_ucode.bin) e stampa le righe di
 *    /dev/kmsg che parlano di e100 o di firmware (il kernel cerca il file in /vendor/firmware per
 *    firmware_class.path=/vendor/firmware);
 *  - stampa "MODULI-CARICATI: <n>" (righe di /proc/modules), "DRM-DRIVER: <nome>" (driver del
 *    primo dispositivo DRM che risponde a DRM_IOCTL_VERSION, o "nessuno") e "PROVA-FINE", poi spegne la macchina.
 */
#define _GNU_SOURCE
#include <dirent.h>
#include <errno.h>
#include <fcntl.h>
#include <net/if.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/ioctl.h>
#include <sys/mount.h>
#include <sys/reboot.h>
#include <sys/socket.h>
#include <sys/stat.h>
#include <sys/syscall.h>
#include <unistd.h>

#include <drm/drm.h>

static void console(void)
{
	int fd = open("/dev/console", O_RDWR);

	if (fd < 0)
		fd = open("/dev/ttyS0", O_RDWR);
	if (fd >= 0) {
		dup2(fd, 0);
		dup2(fd, 1);
		dup2(fd, 2);
	}
}

/* Valore del parametro "chiave=" nella riga di comando del kernel (o NULL). */
static char *parametro(const char *chiave)
{
	static char riga[4096];
	size_t n = strlen(chiave);
	char *p;
	FILE *f = fopen("/proc/cmdline", "r");

	if (!f)
		return NULL;
	if (!fgets(riga, sizeof(riga), f)) {
		fclose(f);
		return NULL;
	}
	fclose(f);
	riga[strcspn(riga, "\n")] = 0;
	for (p = strtok(riga, " "); p; p = strtok(NULL, " "))
		if (!strncmp(p, chiave, n) && p[n] == '=')
			return p + n + 1;
	return NULL;
}

static int righe_di(const char *percorso)
{
	char buf[1024];
	int n = 0;
	FILE *f = fopen(percorso, "r");

	if (!f)
		return -1;
	while (fgets(buf, sizeof(buf), f))
		n++;
	fclose(f);
	return n;
}

/* Nome del driver DRM come lo vede lo spazio utente (DRM_IOCTL_VERSION, quello che legge
 * libdrm/minigbm con drmGetVersion): per lo schermo di base e' "simpledrm". */
static void driver_drm(void)
{
	char nome[64] = "", percorso[64];
	struct drm_version v;
	int fd, i;

	for (i = 0; i < 4; i++) {
		snprintf(percorso, sizeof(percorso), "/dev/dri/card%d", i);
		fd = open(percorso, O_RDWR);
		if (fd < 0)
			continue;
		memset(&v, 0, sizeof(v));
		v.name = nome;
		v.name_len = sizeof(nome) - 1;
		if (ioctl(fd, DRM_IOCTL_VERSION, &v) == 0) {
			nome[v.name_len < sizeof(nome) - 1 ? v.name_len : sizeof(nome) - 1] = 0;
			printf("DRM-DRIVER: %s (%s)\n", nome, percorso);
			close(fd);
			return;
		}
		close(fd);
	}
	printf("DRM-DRIVER: nessuno\n");
}

static int carica_modulo(const char *percorso)
{
	int fd = open(percorso, O_RDONLY | O_CLOEXEC);
	long r;

	if (fd < 0)
		return -1;
	r = syscall(SYS_finit_module, fd, "", 0);
	close(fd);
	return (r == 0 || errno == EEXIST) ? 0 : -1;
}

/* Prova del firmware: vedere il commento in testa al file. */
static void prova_firmware(char *dispositivo, char *moduli)
{
	char *mod, percorso[512], link[512], dest[256], nome_if[IFNAMSIZ] = "";
	char rec[8192];
	struct ifreq ifr;
	struct dirent *e;
	DIR *d;
	ssize_t n, l;
	int s, fd;

	if (mount(dispositivo, "/vendor", "ext4", MS_RDONLY, NULL)) {
		printf("FIRMWARE-PROVA: mount di %s in /vendor fallito: %s\n", dispositivo, strerror(errno));
		return;
	}
	while ((mod = strsep(&moduli, ",")) != NULL) {
		if (!*mod)
			continue;
		snprintf(percorso, sizeof(percorso), "/vendor/lib/modules/%s", mod);
		if (carica_modulo(percorso))
			printf("MODULO-NO: %s: %s\n", mod, strerror(errno));
		else
			printf("MODULO-CARICATO: %s\n", mod);
	}
	sleep(2);
	d = opendir("/sys/class/net");
	while (d && (e = readdir(d))) {
		if (e->d_name[0] == '.')
			continue;
		snprintf(link, sizeof(link), "/sys/class/net/%s/device/driver", e->d_name);
		l = readlink(link, dest, sizeof(dest) - 1);
		if (l > 0) {
			dest[l] = 0;
			if (!strcmp(strrchr(dest, '/') ? strrchr(dest, '/') + 1 : dest, "e100"))
				snprintf(nome_if, sizeof(nome_if), "%.15s", e->d_name);
		}
	}
	if (d)
		closedir(d);
	if (!*nome_if) {
		printf("FIRMWARE-PROVA: nessuna interfaccia del driver e100\n");
		return;
	}
	s = socket(AF_INET, SOCK_DGRAM, 0);
	memset(&ifr, 0, sizeof(ifr));
	snprintf(ifr.ifr_name, sizeof(ifr.ifr_name), "%s", nome_if);
	if (s < 0 || ioctl(s, SIOCGIFFLAGS, &ifr) < 0) {
		printf("FIRMWARE-PROVA: SIOCGIFFLAGS su %s fallita: %s\n", nome_if, strerror(errno));
		return;
	}
	ifr.ifr_flags |= IFF_UP;
	if (ioctl(s, SIOCSIFFLAGS, &ifr) < 0)
		printf("FIRMWARE-PROVA: SIOCSIFFLAGS su %s fallita: %s\n", nome_if, strerror(errno));
	else
		printf("INTERFACCIA-SU: %s\n", nome_if);
	sleep(1);
	fd = open("/dev/kmsg", O_RDONLY | O_NONBLOCK);
	while (fd >= 0 && (n = read(fd, rec, sizeof(rec) - 1)) > 0) {
		rec[n] = 0;
		if (strstr(rec, "e100") || strstr(rec, "irmware") || strstr(rec, "Loaded FW"))
			printf("KMSG: %s", strchr(rec, ';') ? strchr(rec, ';') + 1 : rec);
	}
}

/* Legge tutto il dispositivo a blocchi di 128 KiB e stampa quanti MiB ha letto e gli errori
 * (prova.leggi=<dispositivo>): serve a distinguere un guasto del driver del disco da uno dell'immagine. */
static void leggi_tutto(const char *dev)
{
	static char buf[131072];
	long long pos = 0, errori = 0;
	ssize_t n;
	int fd = open(dev, O_RDONLY);

	if (fd < 0) {
		printf("LETTURA-DISCO: open %s fallita: %s\n", dev, strerror(errno));
		return;
	}
	for (;;) {
		n = pread(fd, buf, sizeof(buf), pos);
		if (n == 0)
			break;
		if (n < 0) {
			if (errori++ < 3)
				printf("LETTURA-DISCO: errore a %lld: %s\n", pos, strerror(errno));
			pos += sizeof(buf);
			continue;
		}
		pos += n;
	}
	close(fd);
	printf("LETTURA-DISCO: %s letti %lld MiB, errori %lld\n", dev, pos >> 20, errori);
}

int main(void)
{
	char *radice, *copia, *dev, *leggi;
	int montato = 0, i;

	mount("proc", "/proc", "proc", 0, NULL);
	mount("sysfs", "/sys", "sysfs", 0, NULL);
	mount("devtmpfs", "/dev", "devtmpfs", 0, NULL);
	console();
	setvbuf(stdout, NULL, _IONBF, 0);
	printf("INIT-MINIMO: avviato\n");

	radice = parametro("prova.radice");
	if (!radice) {
		printf("ROOT-NO: manca prova.radice= nella riga di comando\n");
	} else {
		copia = strdup(radice);
		for (i = 0; i < 30 && !montato; i++) {
			char lista[512];
			char *resto = lista;

			strncpy(lista, copia, sizeof(lista) - 1);
			lista[sizeof(lista) - 1] = 0;
			while ((dev = strsep(&resto, ",")) && !montato) {
				struct stat st;

				if (!*dev || stat(dev, &st))
					continue;
				if (mount(dev, "/mnt", "ext4", MS_RDONLY, NULL) == 0) {
					char marcatore[256] = "";
					FILE *f = fopen("/mnt/CHUWI-MARKER", "r");

					if (f) {
						if (fgets(marcatore, sizeof(marcatore), f))
							marcatore[strcspn(marcatore, "\n")] = 0;
						fclose(f);
					}
					printf("ROOT-OK %s %s\n", dev, marcatore);
					montato = 1;
				} else {
					printf("MOUNT-FALLITO %s: %s\n", dev, strerror(errno));
				}
			}
			if (!montato)
				sleep(1);
		}
		if (!montato)
			printf("ROOT-NO: nessun dispositivo di (%s) montabile\n", radice);
	}
	if (parametro("prova.vendor") && parametro("prova.moduli")) {
		char *dv = strdup(parametro("prova.vendor"));

		prova_firmware(dv, strdup(parametro("prova.moduli")));
	}
	leggi = parametro("prova.leggi");
	if (leggi)
		leggi_tutto(strdup(leggi));
	printf("MODULI-CARICATI: %d\n", righe_di("/proc/modules"));
	driver_drm();
	printf("PROVA-FINE\n");
	sync();
	reboot(RB_POWER_OFF);
	for (;;)
		sleep(1);
}
