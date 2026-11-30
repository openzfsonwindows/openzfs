// SPDX-License-Identifier: CDDL-1.0
/*
 * This file and its contents are supplied under the terms of the
 * Common Development and Distribution License ("CDDL"), version 1.0.
 * You may only use this file in accordance with the terms of version
 * 1.0 of the CDDL.
 *
 * A full copy of the text of the CDDL should have accompanied this
 * source.  A copy of the CDDL is also available via the Internet at
 * https://opensource.org/license/CDDL-1.0.
 */

/*
 * SIMD support:
 *
 * Following functions should be called to determine whether CPU feature
 * is supported. All functions are usable in kernel and user space.
 * If a SIMD algorithm is using more than one instruction set
 * all relevant feature test functions should be called.
 *
 * Supported features:
 *   zfs_neon_available()
 *   zfs_sha256_available()
 *   zfs_sha512_available()
 *   zfs_aesv8_available()
 *   zfs_pmull_available()
 */

#ifndef _WINDOWS_SIMD_AARCH64_H
#define	_WINDOWS_SIMD_AARCH64_H

#include <sys/types.h>

#define	kfpu_allowed()		1
#define	kfpu_initialize(tsk)	do {} while (0)
#define	kfpu_init()		(0)
#define	kfpu_fini()		do {} while (0)
extern uint32_t kfpu_state;

/*
 * The caller declares a kfpu_ctx_t for each region of FPU use. It holds the
 * state KeSaveExtendedProcessorState() saved, until kfpu_end() restores it.
 */
typedef struct kfpu_ctx {
	NTSTATUS	saveStatus;
	XSTATE_SAVE	SaveState;
} kfpu_ctx_t;

#define	kfpu_begin(ctx) \
	((ctx)->saveStatus = \
	KeSaveExtendedProcessorState(kfpu_state, &(ctx)->SaveState))

#define	kfpu_end(ctx) \
	do { \
		if (NT_SUCCESS((ctx)->saveStatus)) \
			KeRestoreExtendedProcessorState(&(ctx)->SaveState); \
	} while (0)

#define	get_ftr(id, __val) {	\
		asm("mrs %0, "#id : "=r" (__val)); \
	}

/*
 * Check if NEON is available
 */
static inline boolean_t
zfs_neon_available(void)
{
	/* All armv8 has neon, macOS only runs on armv8 */
	return (B_TRUE);
}

/*
 * Check if SHA256 is available
 */
static inline boolean_t
zfs_sha256_available(void)
{
	uint64_t ftr;
	get_ftr(ID_AA64ISAR0_EL1, ftr);
	return ((ftr >> 12) & 0x3);
}

/*
 * Check if SHA512 is available
 */
static inline boolean_t
zfs_sha512_available(void)
{
	uint64_t ftr;
	get_ftr(ID_AA64ISAR0_EL1, ftr);
	/* ISAR0.SHA2 is 1 for SHA256 alone, and 2 once SHA512 is there too. */
	return (((ftr >> 12) & 0xf) >= 2);
}

/*
 * Check if AESV8 is available
 */
static inline boolean_t
zfs_aesv8_available(void)
{
	uint64_t ftr;
	get_ftr(ID_AA64ISAR0_EL1, ftr);
	return ((ftr >> 4) & 0xf);
}

/*
 * Check if PMULL (64x64 -> 128 bit polynomial multiply) is available
 */
static inline boolean_t
zfs_pmull_available(void)
{
	uint64_t ftr;
	get_ftr(ID_AA64ISAR0_EL1, ftr);
	/*
	 * ISAR0.AES, bits [7:4], is 1 for the AES instructions alone, and 2
	 * once PMULL/PMULL2 are there too. Bits [11:8] are SHA1.
	 */
	return (((ftr >> 4) & 0xf) >= 2);
}

#endif /* _WINDOWS_SIMD_AARCH64_H */
