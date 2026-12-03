// SPDX-License-Identifier: GPL-2.0-or-later
//
// String conversion routines

#ifndef INKSCAPE_UTIL_STRING_STRING_CONVERT_H
#define INKSCAPE_UTIL_STRING_STRING_CONVERT_H

#include <string>
#include <cstdint>

namespace Inkscape {

// Convert single Unicode character into UTF8-encoded string
std::string unicode_char_to_utf8(uint32_t unicode);

} // namespace Inkscape

#endif // INKSCAPE_UTIL_STRING_STRING_CONVERT_H
