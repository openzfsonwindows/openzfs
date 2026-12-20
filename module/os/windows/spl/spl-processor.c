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
 *
 * Copyright (C) 2017 Jorgen Lundman <lundman@lundman.net>
 *
 */

#include <sys/processor.h>
#include <sys/simd.h>

/* Holds the flags for KeSaveExtendedProcessorState() in simd.h */
uint32_t kfpu_state = 0;

uint32_t
cpu_number(void)
{
	uint32_t cpuid;
	cpuid = (uint32_t)KeGetCurrentProcessorIndex();
	return (cpuid % max_ncpus);
}

uint32_t
getcpuid()
{
	uint32_t cpuid;
	cpuid = (uint32_t)KeGetCurrentProcessorIndex();
	return (cpuid % max_ncpus);
}

#if defined(__x86_64__)
/*
 * kfpu_begin() hands this mask to KeSaveExtendedProcessorState(), and only the
 * components in it are saved and restored. A mask of 0 saves nothing, not
 * even the AVX and AVX-512 upper state of the thread we are running in.
 * Ask for what the OS has enabled and the SIMD code can touch.
 *
 * This does not preserve xmm6-xmm15, which the MS x64 ABI makes non-volatile:
 * kfpu_begin()/kfpu_end() save and restore those themselves.
 */
static void
kfpu_state_init(void)
{
	RTL_OSVERSIONINFOW vi = { sizeof (vi) };

	kfpu_state = (uint32_t)RtlGetEnabledExtendedFeatures(
	    XSTATE_MASK_LEGACY | XSTATE_MASK_AVX | XSTATE_MASK_AVX512);

	/*
	 * Windows 7 bugchecks (0x131) if the mask is zero or includes the x87
	 * and SSE bits: it only takes the extended components. Without AVX
	 * the mask is 0 and kfpu_begin() skips the call.
	 */
	if (NT_SUCCESS(RtlGetVersion(&vi)) &&
	    (vi.dwMajorVersion < 6 ||
	    (vi.dwMajorVersion == 6 && vi.dwMinorVersion < 2)))
		kfpu_state &= ~(uint32_t)XSTATE_MASK_LEGACY;

	dprintf("SPL: kfpu mask 0x%x\n", kfpu_state);
}
#endif

int
spl_processor_init(void)
{
#if defined(__x86_64__)
	kfpu_state_init();
	dprintf("CPUID: %s%s%s%s%s%s%s\n",
	    zfs_osxsave_available() ? "osxsave " : "",
	    zfs_sse_available() ? "sse " : "",
	    zfs_sse2_available() ? "sse2 " : "",
	    zfs_sse3_available() ? "sse3 " : "",
	    zfs_ssse3_available() ? "ssse3 " : "",
	    zfs_sse4_1_available() ? "sse4.1 " : "",
	    zfs_sse4_2_available() ? "sse4.2 " : "");
	dprintf("CPUID: %s%s%s%s%s%s%s\n",
	    zfs_avx_available() ? "avx " : "",
	    zfs_avx2_available() ? "avx2 " : "",
	    zfs_aes_available() ? "aes " : "",
	    zfs_pclmulqdq_available() ? "pclmulqdq " : "",
	    zfs_avx512f_available() ? "avx512f " : "",
	    zfs_movbe_available() ? "movbe " : "",
	    zfs_shani_available() ? "sha-ni " : "");
#endif

	return (0);
}
