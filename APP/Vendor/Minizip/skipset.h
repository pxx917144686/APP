
























































#ifndef SKIPSET_H
#define SKIPSET_H

#include <stdlib.h>     
#include <stddef.h>     
#include <setjmp.h>     
#include <errno.h>      
#include <time.h>       
#include <assert.h>     
#include "ints.h"       
















typedef struct {
    ui64_t state;       
    ui64_t inc;         
} set_rand_t;


static void set_seed(set_rand_t *gen, ui64_t seed, ui64_t seq) {
    gen->inc = (seq << 1) | 1;
    gen->state = (seed + gen->inc) * 6364136223846793005ULL + gen->inc;
}

static void set_uniq(set_rand_t *gen, const void *ptr) {
    set_seed(gen, ((ui64_t)(ptrdiff_t)ptr << 32) ^
                  ((ui64_t)time(NULL) << 12) ^ clock(), 0);
}

static ui32_t set_rand(set_rand_t *gen) {
    ui32_t mix;
    int rot;
    ui64_t state = gen->state;
    gen->state = state * 6364136223846793005ULL + gen->inc;
    mix = (ui32_t)(((state >> 18) ^ state) >> 27);
    rot = state >> 59;
    return (mix >> rot) | (mix << ((-rot) & 31));
}



typedef struct set_node_s set_node_t;
struct set_node_s {
    set_key_t key;          
    i16_t size;             
    i16_t fill;             
    set_node_t **right;     
};



typedef struct set_s {
    set_node_t *head;       
    set_node_t *path;       
    set_node_t *node;       
    i16_t depth;            
    ui64_t ran;             
    set_rand_t gen;         
    jmp_buf env;            
#ifdef SET_TRACK
    size_t allocs;          
    size_t memory;          
#endif
} set_t;






#ifdef SET_TRACK

#  if defined(_WIN32)
#    include <malloc.h>
#    define SET_ALLOC_SIZE(ptr) _msize(ptr)
#  elif defined(__MACH__)
#    include <malloc/malloc.h>
#    define SET_ALLOC_SIZE(ptr) malloc_size(ptr)
#  elif defined(__linux__)
#    include <malloc.h>
#    define SET_ALLOC_SIZE(ptr) malloc_usable_size(ptr)
#  elif defined(__FreeBSD__)
#    include <malloc_np.h>
#    define SET_ALLOC_SIZE(ptr) malloc_usable_size(ptr)
#  elif defined(__NetBSD__)
#    include <jemalloc/jemalloc.h>
#    define SET_ALLOC_SIZE(ptr) malloc_usable_size(ptr)
#  else     
#    define SET_ALLOC_SIZE(ptr) 0
#  endif

static void *set_alloc(set_t *set, void *ptr, size_t size) {
    size_t had = ptr == NULL ? 0 : SET_ALLOC_SIZE(ptr);
    void *mem = realloc(ptr, size);
    if (mem == NULL)
        longjmp(set->env, ENOMEM);
    set->allocs += ptr == NULL;
    set->memory += SET_ALLOC_SIZE(mem) - had;
    return mem;
}
static void set_free(set_t *set, void *ptr) {
    if (ptr != NULL) {
        set->allocs--;
        set->memory -= SET_ALLOC_SIZE(ptr);
        free(ptr);
    }
}
#else

static void *set_alloc(set_t *set, void *ptr, size_t size) {
    void *mem = realloc(ptr, size);
    if (mem == NULL)
        longjmp(set->env, ENOMEM);
    return mem;
}
static void set_free(set_t *set, void *ptr) {
    (void)set;
    free(ptr);
}
#endif





static void set_grow(set_t *set, set_node_t *node, int want, int fill) {
    int i;
    if (node->size < want) {
        int more = node->size ? node->size : 1;
        while (more < want)
            more <<= 1;
        node->right = set_alloc(set, node->right,
                                (size_t)more * sizeof(set_node_t *));
        node->size = (i16_t)more;
    }
    if (fill)
        for (i = node->fill; i < want; i++)
            node->right[i] = set->head;
    node->fill = (i16_t)want;
}


static set_node_t *set_node(set_t *set) {
    set_node_t *node = set_alloc(set, NULL, sizeof(set_node_t));
    node->size = 0;
    node->fill = 0;
    node->right = NULL;
    return node;
}


static void set_sweep(set_t *set) {
    set_node_t *step = set->head->right[0];
    while (step != set->head) {
        set_node_t *next = step->right[0];      
        set_drop(set, step->key);
        set_free(set, step->right);
        set_free(set, step);
        step = next;
    }
}







SKIPSET_EXPORT void set_start(set_t *set) {
#ifdef SET_TRACK
    set->allocs = 0;
    set->memory = 0;
#endif
    set->head = set->path = set->node = NULL;   
    set->path = set_node(set);
    set->head = set_node(set);
    set_grow(set, set->head, 1, 1); 
    *(unsigned char *)&set->head->key = 137;    
    set->depth = 0;
    set_uniq(&set->gen, set);
    set->ran = 1;
}



SKIPSET_EXPORT int set_ok(set_t *set) {
    return set->head != NULL &&
           set->head->right != NULL &&
           *(unsigned char *)&set->head->key == 137;
}

#if 0       


SKIPSET_EXPORT void set_clear(set_t *set) {
    assert(set_ok(set) && "improper use");

    
    set_sweep(set);

    

    set->head->right[0] = set->head;
    set->head->fill = 1;
    set->path->fill = 0;
    set->depth = 0;
}
#endif





SKIPSET_EXPORT void set_end(set_t *set) {
    if (set->head != NULL) {
        
        if (set->head->right != NULL) {
            set_sweep(set);
            set_free(set, set->head->right);
        }
        set_free(set, set->head);
        set->head = NULL;
    }
    if (set->path != NULL) {
        
        set_free(set, set->path->right);
        set_free(set, set->path);
        set->path = NULL;
    }
    if (set->node != NULL) {
        
        set_drop(set, set->node->key);
        set_free(set, set->node->right);
        set_free(set, set->node);
        set->node = NULL;
    }
}



SKIPSET_EXPORT int set_found(set_t *set, set_key_t key) {
    set_node_t *head, *here;
    int i;
    assert(set_ok(set) && "improper use");

    
    head = set->head;
    here = head;
    i = set->depth;
    set_grow(set, set->path, i + 1, 0);
    do {
        while (here->right[i] != head &&
               set_cmp(here->right[i]->key, key) < 0)
            here = here->right[i];
        set->path->right[i] = here;
    } while (i--);

    
    here = here->right[0];
    return here != head && set_cmp(here->key, key) == 0;
}


SKIPSET_EXPORT int set_insert(set_t *set, set_key_t key) {
    int level = 0;
    int bit;
    int i;
    assert(set_ok(set) && "improper use");

    if (set_found(set, key))
        
        return 1;

    

    for (;;) {
        if (set->ran == 1)
            
            set->ran = set_rand(&set->gen) | (1ULL << 32);
        bit = set->ran & 1;
        set->ran >>= 1;
        if (bit)
            break;
        assert(level < 32767 &&
               "Overhead, without any fuss, the stars were going out.");
        level++;
    }
    if (level > set->depth) {
        
        set_grow(set, set->path, level + 1, 1);
        set_grow(set, set->head, level + 1, 1);
        set->depth = (i16_t)level;
    }

    

    set->node = set_node(set);
    set->node->key = key;
    set_grow(set, set->node, level + 1, 0);
    for (i = 0; i <= level; i++) {
        set->node->right[i] = set->path->right[i]->right[i];
        set->path->right[i]->right[i] = set->node;
    }
    set->node = NULL;
    return 0;
}

#else
#error ** another skiplist set already created here

#endif
