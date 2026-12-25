// MinGW compatibility for the DirectShow base classes (third_party).
// The upstream sources use MSVC SAL annotations, which GCC does not define.
// Locally these annotations are documentation only, so disable them.
#pragma once
#include <algorithm>
#include <memory>
#include <new>
#include <tuple>
#include <type_traits>
#include <utility>

#define __in
#define __in_opt
#define __out
#define __out_opt
#define __inout
#define __inout_opt
#define __deref_in
#define __deref_inout_opt
#define __deref_out
#define __deref_out_opt
#define __in_bcount(x)
#define __in_bcount_opt(x)
#define __in_ecount(x)
#define __in_ecount_opt(x)
#define __inout_ecount_full(x)
#define __out_bcount(x)
#define __out_bcount_part(x, y)
#define __out_ecount(x)
#define __out_ecount_part(x, y)
#define __out_range(x, y)
#define __deref_out_range(x, y)
#define __range(x, y)
#define __field_ecount_opt(x)
#define __success(expr)

// Windows SDK's strmif.h/obs.h normally define this as MSVC's
// __declspec(novtable); MinGW's headers do not. It is an optimization hint.
#ifndef AM_NOVTABLE
#define AM_NOVTABLE
#endif

// Missing from MinGW's amvideo.h (the MSVC DirectShow SDK defines these).
#ifndef TRUECOLOR
#define TRUECOLOR(pbmi) ((TRUECOLORINFO *)(((LPBYTE)&((pbmi)->bmiHeader)) + (pbmi)->bmiHeader.biSize))
#endif
#ifndef COLORS
#define COLORS(pbmi) ((RGBQUAD *)(((LPBYTE)&((pbmi)->bmiHeader)) + (pbmi)->bmiHeader.biSize))
#endif

// Additional DirectShow amvideo.h macros missing from MinGW.
#ifndef SIZE_MASKS
#define SIZE_MASKS (iMASK_COLORS * sizeof(DWORD))
#endif
#ifndef SIZE_PREHEADER
#define SIZE_PREHEADER (FIELD_OFFSET(VIDEOINFOHEADER, bmiHeader))
#endif
#ifndef PALETTISED
#define PALETTISED(pbmi) ((pbmi)->bmiHeader.biBitCount <= iPALETTE)
#endif
#ifndef WIDTHBYTES
#define WIDTHBYTES(bits) ((DWORD)(((bits) + 31) & (~31)) / 8)
#endif
#ifndef DIBWIDTHBYTES
#define DIBWIDTHBYTES(bi) (DWORD)WIDTHBYTES((DWORD)(bi).biWidth * (DWORD)(bi).biBitCount)
#endif
#ifndef _DIBSIZE
#define _DIBSIZE(bi) (DIBWIDTHBYTES(bi) * (DWORD)(bi).biHeight)
#endif
#ifndef DIBSIZE
#define DIBSIZE(bi) ((bi).biHeight < 0 ? (-1) * (_DIBSIZE(bi)) : _DIBSIZE(bi))
#endif
