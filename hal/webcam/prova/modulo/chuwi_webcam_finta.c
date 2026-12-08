// SPDX-License-Identifier: GPL-2.0
/*
 * chuwi_webcam_finta: webcam V4L2 finta per le prove del binario 5-D (solo QEMU / prove, mai nel prodotto).
 *
 * Perche': in QEMU non c'e' una webcam emulata e il gadget UVC (f_uvc) non puo' collegarsi a dummy_hcd, che
 * non supporta i trasferimenti isocroni. Questo modulo da' al provider "external camera" di AOSP quello che gli
 * serve da una webcam UVC vista dallo spazio utente: due nodi /dev/videoN come quelli di uvcvideo, il primo
 * di cattura (V4L2_CAP_VIDEO_CAPTURE, formato MJPEG) e il secondo di metadati (V4L2_CAP_META_CAPTURE).
 * NON prova uvcvideo ne' lo stack USB.
 *
 * Comando: /sys/devices/platform/chuwi-webcam-finta/
 *   connected          scrivere 1 = "collega" la webcam (registra i due nodi, ueventd crea /dev/videoN),
 *                      0 = "stacca" (cancella i nodi; chi li aveva aperti riceve errori, come con uvcvideo)
 *   jpg_640x480        scrivere con "cat file.jpg >" il fotogramma MJPEG trasmesso a 640x480
 *   jpg_1280x720       idem a 1280x720
 * Il fotogramma e' sempre lo stesso; a 30 fps (o 15 fps, scelti con VIDIOC_S_PARM).
 *
 * R-D5a (verso delle fotocamere USB interne): lo stesso dispositivo mostra, come un dispositivo USB, i file che il provider legge
 * per decidere il verso della camera (hal/webcam/verso-usb): idVendor (marcatore "dispositivo USB"), product, removable
 * (fixed | removable | unknown, scrivibile) e physical_location/panel (front | back | top | ..., scrivibile); e nome_v4l2 (scrivibile)
 * e' il nome del nodo di cattura (di uvcvideo: "<product>: <interfaccia>"). Si scrivono PRIMA di "collegare". Di serie: removable=unknown
 * (esterna), nessun panel, nome "chuwi_webcam_finta": il comportamento di sempre. Sono i file, non il kernel: il tragitto
 * firmware -> sysfs lo fa il kernel vero (vedi analisi/fotocamere-usb-verso.md).
 * Scritto da zero per il nostro progetto, sullo schema dei driver di prova del kernel (vivid, vimc).
 */
#include <linux/atomic.h>
#include <linux/delay.h>
#include <linux/list.h>
#include <linux/module.h>
#include <linux/mutex.h>
#include <linux/platform_device.h>
#include <linux/slab.h>
#include <linux/spinlock.h>
#include <linux/vmalloc.h>
#include <linux/workqueue.h>
#include <media/v4l2-dev.h>
#include <media/v4l2-device.h>
#include <media/v4l2-fh.h>
#include <media/v4l2-ioctl.h>
#include <media/videobuf2-v4l2.h>
#include <media/videobuf2-vmalloc.h>

#define NOME "chuwi_webcam_finta"

/* R-D5a: attributi che imitano quelli di un dispositivo USB (scrivibili solo dalla prova, prima di "collegare") */
static char attr_removable[16] = "unknown";
static char attr_panel[16] = "unknown";
static char attr_nome[32] = NOME;
#define MAX_JPG (3U << 20)

struct dimensione {
	unsigned int w, h;
};
static const struct dimensione dimensioni[] = { { 640, 480 }, { 1280, 720 } };
static const unsigned int fps_elenco[] = { 30, 15 };
#define N_DIM ARRAY_SIZE(dimensioni)
#define N_FPS ARRAY_SIZE(fps_elenco)

struct blob {
	u8 *dati;
	size_t lunghezza;
};
static struct blob blobs[N_DIM];
static DEFINE_MUTEX(blob_lock);

struct fc_buf {
	struct vb2_v4l2_buffer vb;
	struct list_head lista;
};

struct fc_inst {
	struct v4l2_device v4l2;
	struct video_device cap, meta;
	struct vb2_queue q;
	struct mutex lock;
	spinlock_t qlock;
	struct list_head buffer;
	struct delayed_work lavoro;
	unsigned int dim, fps, sequenza;
	bool in_corso;
};

static struct platform_device *pdev;
static struct fc_inst *inst;
static DEFINE_MUTEX(plug_lock);
static atomic_t contatore = ATOMIC_INIT(0);

static unsigned int sizeimage_di(unsigned int d)
{
	return dimensioni[d].w * dimensioni[d].h * 2;
}

/* ---- ioctl del nodo di cattura ---- */
static int fc_querycap(struct file *file, void *priv, struct v4l2_capability *cap)
{
	strscpy(cap->driver, NOME, sizeof(cap->driver));
	strscpy(cap->card, "Webcam finta (prova)", sizeof(cap->card));
	strscpy(cap->bus_info, "platform:chuwi-webcam-finta", sizeof(cap->bus_info));
	return 0;
}

static int fc_enum_fmt(struct file *file, void *priv, struct v4l2_fmtdesc *f)
{
	if (f->index)
		return -EINVAL;
	f->pixelformat = V4L2_PIX_FMT_MJPEG;
	f->flags = V4L2_FMT_FLAG_COMPRESSED;
	return 0;
}

static void riempi_pix(struct fc_inst *i, unsigned int d, struct v4l2_pix_format *p)
{
	p->width = dimensioni[d].w;
	p->height = dimensioni[d].h;
	p->pixelformat = V4L2_PIX_FMT_MJPEG;
	p->field = V4L2_FIELD_NONE;
	p->bytesperline = 0;
	p->sizeimage = sizeimage_di(d);
	p->colorspace = V4L2_COLORSPACE_JPEG;
}

static unsigned int dimensione_vicina(u32 w, u32 h)
{
	unsigned int k, migliore = 0, dm = ~0U;

	for (k = 0; k < N_DIM; k++) {
		unsigned int dw = abs((int)dimensioni[k].w - (int)w);
		unsigned int dh = abs((int)dimensioni[k].h - (int)h);

		if (dw + dh < dm) {
			dm = dw + dh;
			migliore = k;
		}
	}
	return migliore;
}

static int fc_g_fmt(struct file *file, void *priv, struct v4l2_format *f)
{
	struct fc_inst *i = video_drvdata(file);

	riempi_pix(i, i->dim, &f->fmt.pix);
	return 0;
}

static int fc_try_fmt(struct file *file, void *priv, struct v4l2_format *f)
{
	struct fc_inst *i = video_drvdata(file);

	riempi_pix(i, dimensione_vicina(f->fmt.pix.width, f->fmt.pix.height), &f->fmt.pix);
	return 0;
}

static int fc_s_fmt(struct file *file, void *priv, struct v4l2_format *f)
{
	struct fc_inst *i = video_drvdata(file);

	if (vb2_is_busy(&i->q))
		return -EBUSY;
	i->dim = dimensione_vicina(f->fmt.pix.width, f->fmt.pix.height);
	riempi_pix(i, i->dim, &f->fmt.pix);
	return 0;
}

static int fc_enum_framesizes(struct file *file, void *priv, struct v4l2_frmsizeenum *fs)
{
	if (fs->pixel_format != V4L2_PIX_FMT_MJPEG || fs->index >= N_DIM)
		return -EINVAL;
	fs->type = V4L2_FRMSIZE_TYPE_DISCRETE;
	fs->discrete.width = dimensioni[fs->index].w;
	fs->discrete.height = dimensioni[fs->index].h;
	return 0;
}

static int fc_enum_frameintervals(struct file *file, void *priv, struct v4l2_frmivalenum *fi)
{
	unsigned int k;
	bool trovata = false;

	if (fi->pixel_format != V4L2_PIX_FMT_MJPEG || fi->index >= N_FPS)
		return -EINVAL;
	for (k = 0; k < N_DIM; k++)
		trovata |= dimensioni[k].w == fi->width && dimensioni[k].h == fi->height;
	if (!trovata)
		return -EINVAL;
	fi->type = V4L2_FRMIVAL_TYPE_DISCRETE;
	fi->discrete.numerator = 1;
	fi->discrete.denominator = fps_elenco[fi->index];
	return 0;
}

static int fc_g_parm(struct file *file, void *priv, struct v4l2_streamparm *p)
{
	struct fc_inst *i = video_drvdata(file);

	if (p->type != V4L2_BUF_TYPE_VIDEO_CAPTURE)
		return -EINVAL;
	memset(&p->parm, 0, sizeof(p->parm));
	p->parm.capture.capability = V4L2_CAP_TIMEPERFRAME;
	p->parm.capture.timeperframe.numerator = 1;
	p->parm.capture.timeperframe.denominator = i->fps;
	p->parm.capture.readbuffers = 2;
	return 0;
}

static int fc_s_parm(struct file *file, void *priv, struct v4l2_streamparm *p)
{
	struct fc_inst *i = video_drvdata(file);
	struct v4l2_fract *t = &p->parm.capture.timeperframe;
	unsigned int k, voluto = 30, migliore = 0, dm = ~0U;

	if (p->type != V4L2_BUF_TYPE_VIDEO_CAPTURE)
		return -EINVAL;
	if (t->numerator && t->denominator)
		voluto = DIV_ROUND_CLOSEST(t->denominator, t->numerator);
	for (k = 0; k < N_FPS; k++) {
		unsigned int d = abs((int)fps_elenco[k] - (int)voluto);

		if (d < dm) {
			dm = d;
			migliore = k;
		}
	}
	i->fps = fps_elenco[migliore];
	return fc_g_parm(file, priv, p);
}

static const struct v4l2_ioctl_ops fc_ioctl_ops = {
	.vidioc_querycap = fc_querycap,
	.vidioc_enum_fmt_vid_cap = fc_enum_fmt,
	.vidioc_g_fmt_vid_cap = fc_g_fmt,
	.vidioc_s_fmt_vid_cap = fc_s_fmt,
	.vidioc_try_fmt_vid_cap = fc_try_fmt,
	.vidioc_enum_framesizes = fc_enum_framesizes,
	.vidioc_enum_frameintervals = fc_enum_frameintervals,
	.vidioc_g_parm = fc_g_parm,
	.vidioc_s_parm = fc_s_parm,
	.vidioc_reqbufs = vb2_ioctl_reqbufs,
	.vidioc_create_bufs = vb2_ioctl_create_bufs,
	.vidioc_prepare_buf = vb2_ioctl_prepare_buf,
	.vidioc_querybuf = vb2_ioctl_querybuf,
	.vidioc_qbuf = vb2_ioctl_qbuf,
	.vidioc_dqbuf = vb2_ioctl_dqbuf,
	.vidioc_expbuf = vb2_ioctl_expbuf,
	.vidioc_streamon = vb2_ioctl_streamon,
	.vidioc_streamoff = vb2_ioctl_streamoff,
};

static const struct v4l2_file_operations fc_fops = {
	.owner = THIS_MODULE,
	.open = v4l2_fh_open,
	.release = vb2_fop_release,
	.read = vb2_fop_read,
	.poll = vb2_fop_poll,
	.mmap = vb2_fop_mmap,
	.unlocked_ioctl = video_ioctl2,
};

/* ---- nodo dei metadati (come quello di uvcvideo: va solo riconosciuto e scartato dal provider) ---- */
static int fc_meta_enum_fmt(struct file *file, void *priv, struct v4l2_fmtdesc *f)
{
	if (f->index)
		return -EINVAL;
	f->pixelformat = V4L2_META_FMT_UVC;
	return 0;
}

static int fc_meta_fmt(struct file *file, void *priv, struct v4l2_format *f)
{
	f->fmt.meta.dataformat = V4L2_META_FMT_UVC;
	f->fmt.meta.buffersize = 1024;
	return 0;
}

static const struct v4l2_ioctl_ops fc_meta_ioctl_ops = {
	.vidioc_querycap = fc_querycap,
	.vidioc_enum_fmt_meta_cap = fc_meta_enum_fmt,
	.vidioc_g_fmt_meta_cap = fc_meta_fmt,
	.vidioc_s_fmt_meta_cap = fc_meta_fmt,
	.vidioc_try_fmt_meta_cap = fc_meta_fmt,
};

static const struct v4l2_file_operations fc_meta_fops = {
	.owner = THIS_MODULE,
	.open = v4l2_fh_open,
	.release = v4l2_fh_release,
	.unlocked_ioctl = video_ioctl2,
};

/* ---- coda dei buffer ---- */
static int fc_queue_setup(struct vb2_queue *q, unsigned int *nbuffers, unsigned int *nplanes,
			  unsigned int sizes[], struct device *alloc_devs[])
{
	struct fc_inst *i = vb2_get_drv_priv(q);
	unsigned int size = sizeimage_di(i->dim);

	if (*nplanes)
		return sizes[0] < size ? -EINVAL : 0;
	*nplanes = 1;
	sizes[0] = size;
	return 0;
}

static int fc_buf_prepare(struct vb2_buffer *vb)
{
	struct fc_inst *i = vb2_get_drv_priv(vb->vb2_queue);

	if (vb2_plane_size(vb, 0) < sizeimage_di(i->dim))
		return -EINVAL;
	return 0;
}

static void fc_buf_queue(struct vb2_buffer *vb)
{
	struct fc_inst *i = vb2_get_drv_priv(vb->vb2_queue);
	struct fc_buf *b = container_of(to_vb2_v4l2_buffer(vb), struct fc_buf, vb);
	unsigned long fl;

	spin_lock_irqsave(&i->qlock, fl);
	list_add_tail(&b->lista, &i->buffer);
	spin_unlock_irqrestore(&i->qlock, fl);
}

static void fc_lavoro(struct work_struct *w)
{
	struct fc_inst *i = container_of(to_delayed_work(w), struct fc_inst, lavoro);
	struct fc_buf *b = NULL;
	unsigned long fl;

	spin_lock_irqsave(&i->qlock, fl);
	if (!list_empty(&i->buffer)) {
		b = list_first_entry(&i->buffer, struct fc_buf, lista);
		list_del(&b->lista);
	}
	spin_unlock_irqrestore(&i->qlock, fl);

	if (b) {
		size_t n = 0;
		void *dst = vb2_plane_vaddr(&b->vb.vb2_buf, 0);

		mutex_lock(&blob_lock);
		if (dst && blobs[i->dim].lunghezza &&
		    blobs[i->dim].lunghezza <= vb2_plane_size(&b->vb.vb2_buf, 0)) {
			n = blobs[i->dim].lunghezza;
			memcpy(dst, blobs[i->dim].dati, n);
		}
		mutex_unlock(&blob_lock);
		vb2_set_plane_payload(&b->vb.vb2_buf, 0, n);
		b->vb.sequence = i->sequenza++;
		b->vb.field = V4L2_FIELD_NONE;
		b->vb.vb2_buf.timestamp = ktime_get_ns();
		vb2_buffer_done(&b->vb.vb2_buf, n ? VB2_BUF_STATE_DONE : VB2_BUF_STATE_ERROR);
	}
	if (READ_ONCE(i->in_corso))
		schedule_delayed_work(&i->lavoro, msecs_to_jiffies(1000 / i->fps));
}

static int fc_start_streaming(struct vb2_queue *q, unsigned int count)
{
	struct fc_inst *i = vb2_get_drv_priv(q);

	i->sequenza = 0;
	WRITE_ONCE(i->in_corso, true);
	schedule_delayed_work(&i->lavoro, msecs_to_jiffies(1000 / i->fps));
	return 0;
}

static void fc_stop_streaming(struct vb2_queue *q)
{
	struct fc_inst *i = vb2_get_drv_priv(q);
	struct fc_buf *b, *tmp;
	unsigned long fl;

	WRITE_ONCE(i->in_corso, false);
	cancel_delayed_work_sync(&i->lavoro);
	spin_lock_irqsave(&i->qlock, fl);
	list_for_each_entry_safe(b, tmp, &i->buffer, lista) {
		list_del(&b->lista);
		vb2_buffer_done(&b->vb.vb2_buf, VB2_BUF_STATE_ERROR);
	}
	spin_unlock_irqrestore(&i->qlock, fl);
}

static const struct vb2_ops fc_qops = {
	.queue_setup = fc_queue_setup,
	.buf_prepare = fc_buf_prepare,
	.buf_queue = fc_buf_queue,
	.start_streaming = fc_start_streaming,
	.stop_streaming = fc_stop_streaming,
};

/* ---- collegamento e distacco ---- */
static void fc_v4l2_release(struct v4l2_device *v)
{
	kfree(container_of(v, struct fc_inst, v4l2));
}

static int fc_plug(void)
{
	struct fc_inst *i;
	int ret;

	i = kzalloc(sizeof(*i), GFP_KERNEL);
	if (!i)
		return -ENOMEM;
	mutex_init(&i->lock);
	spin_lock_init(&i->qlock);
	INIT_LIST_HEAD(&i->buffer);
	INIT_DELAYED_WORK(&i->lavoro, fc_lavoro);
	i->dim = 0;
	i->fps = 30;
	snprintf(i->v4l2.name, sizeof(i->v4l2.name), "chuwi-finta-%d", atomic_inc_return(&contatore));
	i->v4l2.release = fc_v4l2_release;
	ret = v4l2_device_register(&pdev->dev, &i->v4l2);
	if (ret) {
		kfree(i);
		return ret;
	}

	i->q.type = V4L2_BUF_TYPE_VIDEO_CAPTURE;
	i->q.io_modes = VB2_MMAP | VB2_READ;
	i->q.drv_priv = i;
	i->q.buf_struct_size = sizeof(struct fc_buf);
	i->q.ops = &fc_qops;
	i->q.mem_ops = &vb2_vmalloc_memops;
	i->q.timestamp_flags = V4L2_BUF_FLAG_TIMESTAMP_MONOTONIC;
	i->q.min_queued_buffers = 2;
	i->q.lock = &i->lock;
	i->q.dev = &pdev->dev;
	ret = vb2_queue_init(&i->q);
	if (ret)
		goto err_dev;

	strscpy(i->cap.name, attr_nome, sizeof(i->cap.name));
	i->cap.v4l2_dev = &i->v4l2;
	i->cap.fops = &fc_fops;
	i->cap.ioctl_ops = &fc_ioctl_ops;
	i->cap.release = video_device_release_empty;
	i->cap.queue = &i->q;
	i->cap.lock = &i->lock;
	i->cap.vfl_dir = VFL_DIR_RX;
	i->cap.device_caps = V4L2_CAP_VIDEO_CAPTURE | V4L2_CAP_STREAMING | V4L2_CAP_READWRITE;
	video_set_drvdata(&i->cap, i);
	ret = video_register_device(&i->cap, VFL_TYPE_VIDEO, -1);
	if (ret)
		goto err_dev;

	strscpy(i->meta.name, NOME "-meta", sizeof(i->meta.name));
	i->meta.v4l2_dev = &i->v4l2;
	i->meta.fops = &fc_meta_fops;
	i->meta.ioctl_ops = &fc_meta_ioctl_ops;
	i->meta.release = video_device_release_empty;
	i->meta.lock = &i->lock;
	i->meta.vfl_dir = VFL_DIR_RX;
	i->meta.device_caps = V4L2_CAP_META_CAPTURE;
	video_set_drvdata(&i->meta, i);
	ret = video_register_device(&i->meta, VFL_TYPE_VIDEO, -1);
	if (ret) {
		video_unregister_device(&i->cap);
		goto err_dev;
	}
	inst = i;
	dev_info(&pdev->dev, "webcam collegata: %s e %s\n", video_device_node_name(&i->cap),
		 video_device_node_name(&i->meta));
	return 0;

err_dev:
	v4l2_device_put(&i->v4l2);
	return ret;
}

static void fc_unplug(void)
{
	struct fc_inst *i = inst;

	inst = NULL;
	/* i nodi spariscono; chi li ha aperti riceve errori e poll() segnala l'errore */
	video_unregister_device(&i->meta);
	video_unregister_device(&i->cap);
	WRITE_ONCE(i->in_corso, false);
	cancel_delayed_work_sync(&i->lavoro);
	vb2_queue_error(&i->q);
	dev_info(&pdev->dev, "webcam staccata\n");
	v4l2_device_put(&i->v4l2);
}

/* ---- sysfs ---- */
static ssize_t connected_show(struct device *dev, struct device_attribute *a, char *buf)
{
	return sysfs_emit(buf, "%d\n", inst ? 1 : 0);
}

static ssize_t connected_store(struct device *dev, struct device_attribute *a, const char *buf, size_t n)
{
	bool v;
	int ret = kstrtobool(buf, &v);

	if (ret)
		return ret;
	mutex_lock(&plug_lock);
	if (v && !inst)
		ret = fc_plug();
	else if (!v && inst)
		fc_unplug();
	mutex_unlock(&plug_lock);
	return ret ? ret : n;
}
static DEVICE_ATTR_RW(connected);

static ssize_t jpg_write(struct file *f, struct kobject *k, const struct bin_attribute *attr, char *buf,
			 loff_t off, size_t count)
{
	struct blob *b = &blobs[(unsigned long)attr->private];
	u8 *nuovo;

	if (off + count > MAX_JPG)
		return -EFBIG;
	mutex_lock(&blob_lock);
	if (off == 0)
		b->lunghezza = 0;
	if (off != b->lunghezza) {
		mutex_unlock(&blob_lock);
		return -EINVAL;
	}
	nuovo = krealloc(b->dati, off + count, GFP_KERNEL);
	if (!nuovo) {
		mutex_unlock(&blob_lock);
		return -ENOMEM;
	}
	b->dati = nuovo;
	memcpy(b->dati + off, buf, count);
	b->lunghezza = off + count;
	mutex_unlock(&blob_lock);
	return count;
}

static struct bin_attribute jpg_640x480 = {
	.attr = { .name = "jpg_640x480", .mode = 0200 },
	.write = jpg_write,
	.private = (void *)0UL,
};
static struct bin_attribute jpg_1280x720 = {
	.attr = { .name = "jpg_1280x720", .mode = 0200 },
	.write = jpg_write,
	.private = (void *)1UL,
};

static ssize_t attr_mostra(const char *v, char *buf)
{
	return sysfs_emit(buf, "%s\n", v);
}
static ssize_t attr_scrivi(char *dest, size_t max, const char *buf, size_t n)
{
	size_t l = strnlen(buf, n);

	while (l && (buf[l - 1] == '\n' || buf[l - 1] == ' '))
		l--;
	if (!l || l >= max)
		return -EINVAL;
	memcpy(dest, buf, l);
	dest[l] = 0;
	return n;
}
static ssize_t idVendor_show(struct device *d, struct device_attribute *a, char *buf)
{
	return attr_mostra("1bcf", buf);
}
static DEVICE_ATTR_RO(idVendor);
static ssize_t product_show(struct device *d, struct device_attribute *a, char *buf)
{
	return attr_mostra("Webcam finta", buf);
}
static DEVICE_ATTR_RO(product);
static ssize_t removable_show(struct device *d, struct device_attribute *a, char *buf)
{
	return attr_mostra(attr_removable, buf);
}
static ssize_t removable_store(struct device *d, struct device_attribute *a, const char *buf, size_t n)
{
	return attr_scrivi(attr_removable, sizeof(attr_removable), buf, n);
}
/* nome "removable" come l'attributo del core: lo si crea qui perche' il dispositivo platform non ne ha uno */
static struct device_attribute dev_attr_removable_finto = __ATTR(removable, 0644, removable_show, removable_store);
static ssize_t nome_v4l2_show(struct device *d, struct device_attribute *a, char *buf)
{
	return attr_mostra(attr_nome, buf);
}
static ssize_t nome_v4l2_store(struct device *d, struct device_attribute *a, const char *buf, size_t n)
{
	return attr_scrivi(attr_nome, sizeof(attr_nome), buf, n);
}
static DEVICE_ATTR_RW(nome_v4l2);
static ssize_t panel_show(struct device *d, struct device_attribute *a, char *buf)
{
	return attr_mostra(attr_panel, buf);
}
static ssize_t panel_store(struct device *d, struct device_attribute *a, const char *buf, size_t n)
{
	return attr_scrivi(attr_panel, sizeof(attr_panel), buf, n);
}
static DEVICE_ATTR_RW(panel);
static struct attribute *physical_location_attrs[] = { &dev_attr_panel.attr, NULL };
static const struct attribute_group physical_location_group = {
	.name = "physical_location",
	.attrs = physical_location_attrs,
};

static int __init fc_init(void)
{
	int ret;

	pdev = platform_device_register_simple("chuwi-webcam-finta", PLATFORM_DEVID_NONE, NULL, 0);
	if (IS_ERR(pdev))
		return PTR_ERR(pdev);
	ret = device_create_file(&pdev->dev, &dev_attr_connected);
	if (!ret)
		ret = device_create_bin_file(&pdev->dev, &jpg_640x480);
	if (!ret)
		ret = device_create_bin_file(&pdev->dev, &jpg_1280x720);
	if (!ret)
		ret = device_create_file(&pdev->dev, &dev_attr_idVendor);
	if (!ret)
		ret = device_create_file(&pdev->dev, &dev_attr_product);
	if (!ret)
		ret = device_create_file(&pdev->dev, &dev_attr_removable_finto);
	if (!ret)
		ret = device_create_file(&pdev->dev, &dev_attr_nome_v4l2);
	if (!ret)
		ret = sysfs_create_group(&pdev->dev.kobj, &physical_location_group);
	if (ret) {
		platform_device_unregister(pdev);
		return ret;
	}
	return 0;
}

static void __exit fc_exit(void)
{
	unsigned int k;

	mutex_lock(&plug_lock);
	if (inst)
		fc_unplug();
	mutex_unlock(&plug_lock);
	platform_device_unregister(pdev);
	for (k = 0; k < N_DIM; k++)
		kfree(blobs[k].dati);
}

module_init(fc_init);
module_exit(fc_exit);
MODULE_DESCRIPTION("Webcam V4L2 finta (MJPEG) per le prove del binario 5-D di CHUWI-ANDROID");
MODULE_LICENSE("GPL");
