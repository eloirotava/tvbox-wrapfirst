/*
 * gbm-shim: libgbm.so.1 for programs that use libmali's GBM.
 *
 * Rockchip's libmali (Utgard r7p0) answers gbm_surface_has_free_buffers() = 0
 * as soon as one buffer is locked. Programs written for Mesa's GBM (Kodi,
 * RetroArch KMS) then release the oldest locked buffer -- the one they just
 * locked -- and use it after it was freed. Mesa answers "free" while fewer
 * than its swapchain buffers are locked.
 *
 * This library is installed as libgbm.so.1 and needs libmali.so, so every
 * other gbm_* call resolves to libmali. It only keeps its own count of the
 * locked buffers of each surface and answers has_free_buffers from it
 * (MAX_LOCKED, as Mesa does with its swapchain). libmali is not modified.
 */
#define _GNU_SOURCE
#include <dlfcn.h>
#include <pthread.h>
#include <stddef.h>

struct gbm_surface;
struct gbm_bo;

#define MAX_LOCKED 2
#define MAX_SURF 8

static struct { struct gbm_surface *s; int locked; } tab[MAX_SURF];
static pthread_mutex_t mu = PTHREAD_MUTEX_INITIALIZER;

static struct gbm_bo *(*real_lock)(struct gbm_surface *);
static void (*real_release)(struct gbm_surface *, struct gbm_bo *);
static void (*real_destroy)(struct gbm_surface *);

static void resolve(void)
{
	if (real_lock)
		return;
	real_release = dlsym(RTLD_NEXT, "gbm_surface_release_buffer");
	real_destroy = dlsym(RTLD_NEXT, "gbm_surface_destroy");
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

struct gbm_bo *gbm_surface_lock_front_buffer(struct gbm_surface *s)
{
	struct gbm_bo *bo;
	int *n;

	resolve();
	bo = real_lock(s);
	if (bo) {
		pthread_mutex_lock(&mu);
		n = slot(s, 1);
		if (n)
			(*n)++;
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

void gbm_surface_destroy(struct gbm_surface *s)
{
	int i;

	resolve();
	pthread_mutex_lock(&mu);
	for (i = 0; i < MAX_SURF; i++)
		if (tab[i].s == s)
			tab[i].s = NULL;
	pthread_mutex_unlock(&mu);
	real_destroy(s);
}
