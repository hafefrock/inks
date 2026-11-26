// SPDX-License-Identifier: GPL-2.0-or-later

#include "string-convert.h"

#include <cassert>
#include <codecvt>
#include <locale>
#include <string>

#include <glib.h>

namespace Inkscape {

std::string unicode_char_to_utf8(uint32_t unicode)
{
    std::string result;
    result.resize(6);
    auto size = g_unichar_to_utf8(unicode, result.data());
    result.resize(size);
    return result;
}

} // namespace Inkscape
