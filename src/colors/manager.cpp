// SPDX-License-Identifier: GPL-2.0-or-later
/*
 * Colors::Manager - Look after the systems in built color spaces
 *
 * Copyright 2023-2026
 *    * Martin Owens <doctormo@geek-2.com>
 *
 * Released under GNU GPL v2+, read the file 'COPYING' for more information.
 */

#include "manager.h"

#include <algorithm>
#include <glib.h>

#include "colors/color.h"

// Each Internal space should be imported here.
#include "spaces/alpha.h"
#include "spaces/cms.h"
#include "spaces/cmyk.h"
#include "spaces/gray.h"
#include "spaces/hsl.h"
#include "spaces/hsluv.h"
#include "spaces/hsv.h"
#include "spaces/lab.h"
#include "spaces/lch.h"
#include "spaces/linear-rgb.h"
#include "spaces/luv.h"
#include "spaces/named.h"
#include "spaces/okhsl.h"
#include "spaces/okhsv.h"
#include "spaces/oklab.h"
#include "spaces/oklch.h"
#include "spaces/rgb.h"
#include "spaces/xyz.h"

namespace Inkscape::Colors {

Manager::Manager()
{
    // SVG 1.1, Color module 4 and 5 support (can be output as CSS string)
    auto hsl   = addSpace(new Space::HSL());
    auto rgb   = addSpace(new Space::RGB(),        {}, hsl);
                 addSpace(new Space::NamedColor(), {}, hsl);
    auto hsv   = addSpace(new Space::HSV());
    auto cmyk  = addSpace(new Space::DeviceCMYK());
    auto oklch = addSpace(new Space::OkLch());
    auto oklab = addSpace(new Space::OkLab());
    auto lab   = addSpace(new Space::Lab(),        {}, hsl);
                 addSpace(new Space::LinearRGB(),  {}, hsl);
                 addSpace(new Space::XYZ(),        {}, hsl);
                 addSpace(new Space::XYZ50(),      {}, hsl);
                 addSpace(new Space::Lch(),        {}, hsl);

    // Non-CSS color spaces, used as color-pickers and hopefully future CSS support
    auto okhsl = addSpace(new Space::OkHsl(), oklch, {});
    auto hsluv = addSpace(new Space::HSLuv(), oklch, {});
                 addSpace(new Space::OkHsv(), oklch, okhsl);
                 addSpace(new Space::Luv(),   lab,   hsluv);

    // Image rendering spaces
    addSpace(new Space::Gray(), rgb, rgb);
    addSpace(new Space::Alpha(), rgb, rgb);

    // Color pickers, not all spaces can be picked by users directed
    addPicker(hsl, Space::Type::HSL);
    addPicker(hsv, Space::Type::HSV);
    addPicker(cmyk, Space::Type::NONE);
    addPicker(hsluv, Space::Type::HSLUV);
    addPicker(okhsl, Space::Type::OKHSL);
    addPicker(oklch, Space::Type::OKHSL);
    // Empty CMS space which is just for registering a color picker type
    addPicker(std::make_shared<Space::CMS>("cms", 0), Space::Type::NONE);
}

/**
 * Add the given space and assume ownership over it.
 *
 * @arg space - A pointer to the new Color Space object.
 * @arg output - A different space used to output this space to a string (data loss expected)
 * @arg picker - A different space used as the default picker for this space.
 *
 */
std::shared_ptr<Space::AnySpace> Manager::addSpace(Space::AnySpace *space, std::shared_ptr<Space::AnySpace> output, std::shared_ptr<Space::AnySpace> picker)
{
    if (find(space->getType())) {
        throw ColorError("Can not add the same color space twice.");
    }
    if (output) {
        space->setOutputFormat(output);
    }
    if (picker) {
        space->setBestPicker(picker);
    }
    _spaces.emplace_back(space);
    for (auto &match : space->getSvgNames()) {
        if (_svg_names_lookup.find(match) != _svg_names_lookup.end()) {
            throw ColorError("Can not add the same svg attribute name twice.");
        }
        _svg_names_lookup[match] = _spaces.back();
    }
    return _spaces.back();
}

/**
 * Add the given space as a template for a color picker, allowing the user to choose
 * colors using this color space format in the user interface.
 *
 * These pickers are actually categories, but for most of all of the pickers there
 * is a one to one correspondence between the internal color space and the picker.
 *
 * Only for CMS spaces so far would the same picker be used for multiple spaces.
 */
void Manager::addPicker(std::shared_ptr<Space::AnySpace> space, Space::Type wheel)
{
    _pickers.emplace_back(new Picker(space->getType(), wheel, space->getName(), space->getIcon()));
}

/**
 * Finds the first global color space matching the given type
 *
 * @arg type - The type enum to match
 */
std::shared_ptr<Space::AnySpace> Manager::find(Space::Type type) const
{
    auto it = std::find_if(_spaces.begin(), _spaces.end(), [type](auto &v) { return v->getType() == type; });
    return it != _spaces.end() ? *it : nullptr;
}

/**
 * Finds the global space matching the given name
 *
 * @arg name - The name of the space as given by getName
 */
std::shared_ptr<Space::AnySpace> Manager::find(std::string const &name) const
{
    auto it = std::find_if(_spaces.begin(), _spaces.end(), [name](auto &v) { return v->getName() == name; });
    return it != _spaces.end() ? *it : nullptr;
}

/**
 * Find a global space matching the svg color space name used in attributes that
 * specify just the color space without a color, we support more than just
 * the standard set for SVG interpolation values for this field.
 *
 * @arg input - The color space string to find/match, case insensitive
 */
std::shared_ptr<Space::AnySpace> Manager::findSvgColorSpace(std::string const &input) const
{
    auto it = _svg_names_lookup.find(input);
    if (it != _svg_names_lookup.end()) {
        return it->second;
    }
    return {};
}

/**
 * Find any color space by a unique integer id attached at creation time. Used for
 * some historical data-model driven UI which can't use void pointers.
 */
std::shared_ptr<Space::AnySpace> Manager::findById(int id) const
{
    auto it = std::find_if(_spaces.begin(), _spaces.end(), [id](auto &v) { return v->getId() == id; });
    return it != _spaces.end() ? *it : nullptr;
}

/**
 * Finds the color picker with this color type, there should only ever be one
 */
std::shared_ptr<Picker> Manager::findPicker(Space::Type type) const
{
    auto it = std::find_if(_pickers.begin(), _pickers.end(), [type](auto &v) { return v->getType() == type; });
    return it != _pickers.end() ? *it : nullptr;
}

} // namespace Inkscape::Colors

/*
  Local Variables:
  mode:c++
  c-file-style:"stroustrup"
  c-file-offsets:((innamespace . 0)(inline-open . 0)(case-label . +))
  indent-tabs-mode:nil
  fill-column:99
  End:
*/
// vim: filetype=cpp:expandtab:shiftwidth=4:tabstop=8:softtabstop=4:fileencoding=utf-8:textwidth=99 :
