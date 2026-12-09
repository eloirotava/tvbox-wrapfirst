/*
 * gbm-shim: libgbm.so.1 for programs that use libmali's GBM.
 *
 * Rockchip's libmali (Utgard r7p0) answers gbm_surface_has_free_buffers() = 0
 * as soon as one buffer is locked. Programs written for Mesa's GBM (Kodi,
 * RetroArch KMS) then release the oldest locked buffer -- the one they just
 * locked -- and use it after it was freed. Mesa answers "free" while fewer
 * than its swapchain buffers are locked.
 *
 * gbm_bo_set_user_data()/gbm_bo_get_user_data() of the same libmali fail for
 * the buffers of a surface: Kodi keeps each buffer's DRM framebuffer there,
 * gets nothing back, and every page flip ends in "Failed to get a new FBO"
 * (the GUI freezes; on some boards Kodi crashes in get_user_data).
 *
 * This library is installed as libgbm.so.1 and needs libmali.so, so every
 * other gbm_* call resolves to libmali. It keeps its own count of the locked
 * buffers of each surface and answers has_free_buffers from it (MAX_LOCKED,
 * as Mesa does with its swapchain), and its own user-data table.
 *
 * It must not wrap gbm_surface_destroy() or gbm_bo_destroy(): with either of
 * them wrapped, Kodi's GUI on the S805 showed dark outlines on every edge
 * (libmali seems to reach them through its exported names). The per-surface
 * state is reset when a surface is created instead, so a reused pointer does
 * not inherit an old count. Destroy callbacks of the user data are not run;
 * a surface's few buffers live as long as it does. libmali is not modified.
 */
#define _GNU_SOURCE
#include <dlfcn.h>
#include <pthread.h>
#include <stddef.h>
#include <stdint.h>

struct gbm_device;
struct gbm_surface;
struct gbm_bo;

#define MAX_LOCKED 2
#define MAX_SURF 8
#define MAX_UD 64

static struct { struct gbm_surface *s; int locked; } tab[MAX_SURF];
static struct { struct gbm_bo *bo; struct gbm_surface *surf; void *data; } ud[MAX_UD];
static pthread_mutex_t mu = PTHREAD_MUTEX_INITIALIZER;

static struct gbm_bo *(*real_lock)(struct gbm_surface *);
static void (*real_release)(struct gbm_surface *, struct gbm_bo *);
static struct gbm_surface *(*real_create)(struct gbm_device *, uint32_t, uint32_t, uint32_t, uint32_t);
static struct gbm_surface *(*real_create_mod)(struct gbm_device *, uint32_t, uint32_t, uint32_t,
					      const uint64_t *, unsigned int);

static void resolve(void)
{
	if (real_lock)
		return;
	real_release = dlsym(RTLD_NEXT, "gbm_surface_release_buffer");
	real_create = dlsym(RTLD_NEXT, "gbm_surface_create");
	real_create_mod = dlsym(RTLD_NEXT, "gbm_surface_create_with_modifiers");
	real_lock = dlsym(RTLD_NEXT, "gbm_surface_lock_front_buffer");
}

static int *slot(struct gbm_surface *s, int add)
{
	int i, f = -1;

	for (i = 0; i < MAX_SURF; i++) {
		if (tab[i].s == s)
			return &tab[i].locked;
		if (!tab[i].s && f < 0)
			f = i;
	}
	if (!add || f < 0)
		return NULL;
	tab[f].s = s;
	tab[f].locked = 0;
	return &tab[f].locked;
}

/* entry of bo (add: create one if missing); called with mu held */
static int ud_find(struct gbm_bo *bo, int add)
{
	int i, f = -1;

	for (i = 0; i < MAX_UD; i++) {
		if (ud[i].bo == bo)
			return i;
		if (!ud[i].bo && f < 0)
			f = i;
	}
	if (!add || f < 0)
		return -1;
	ud[f].bo = bo;
	ud[f].surf = NULL;
	ud[f].data = NULL;
	return f;
}

/* a new surface (maybe at a freed one's address) starts with no state */
static struct gbm_surface *forget(struct gbm_surface *s)
{
	int i;

	if (!s)
		return s;
	pthread_mutex_lock(&mu);
	for (i = 0; i < MAX_SURF; i++)
		if (tab[i].s == s)
			tab[i].s = NULL;
	for (i = 0; i < MAX_UD; i++)
		if (ud[i].bo && ud[i].surf == s)
			ud[i].bo = NULL;
	pthread_mutex_unlock(&mu);
	return s;
}

struct gbm_surface *gbm_surface_create(struct gbm_device *dev, uint32_t w, uint32_t h,
				       uint32_t format, uint32_t flags)
{
	resolve();
	return forget(real_create(dev, w, h, format, flags));
}

struct gbm_surface *gbm_surface_create_with_modifiers(struct gbm_device *dev, uint32_t w,
						      uint32_t h, uint32_t format,
						      const uint64_t *mods, unsigned int n)
{
	resolve();
	return real_create_mod ? forget(real_create_mod(dev, w, h, format, mods, n)) : NULL;
}

void gbm_bo_set_user_data(struct gbm_bo *bo, void *data,
			  void (*destroy)(struct gbm_bo *, void *))
{
	int i;

	(void)destroy;
	pthread_mutex_lock(&mu);
	i = ud_find(bo, 1);
	if (i >= 0)
		ud[i].data = data;
	pthread_mutex_unlock(&mu);
}

void *gbm_bo_get_user_data(struct gbm_bo *bo)
{
	void *data = NULL;
	int i;

	pthread_mutex_lock(&mu);
	i = ud_find(bo, 0);
	if (i >= 0)
		data = ud[i].data;
	pthread_mutex_unlock(&mu);
	return data;
}

struct gbm_bo *gbm_surface_lock_front_buffer(struct gbm_surface *s)
{
	struct gbm_bo *bo;
	int *n;

	resolve();
	bo = real_lock(s);
	if (bo) {
		int i;

		pthread_mutex_lock(&mu);
		n = slot(s, 1);
		if (n)
			(*n)++;
		i = ud_find(bo, 1);
		if (i >= 0)
			ud[i].surf = s;
		pthread_mutex_unlock(&mu);
	}
	return bo;
}

void gbm_surface_release_buffer(struct gbm_surface *s, struct gbm_bo *bo)
{
	int *n;

	resolve();
	pthread_mutex_lock(&mu);
	n = slot(s, 0);
	if (n && *n > 0)
		(*n)--;
	pthread_mutex_unlock(&mu);
	real_release(s, bo);
}

int gbm_surface_has_free_buffers(struct gbm_surface *s)
{
	int *n, r;

	pthread_mutex_lock(&mu);
	n = slot(s, 0);
	r = !n || *n < MAX_LOCKED;
	pthread_mutex_unlock(&mu);
	return r;
}
