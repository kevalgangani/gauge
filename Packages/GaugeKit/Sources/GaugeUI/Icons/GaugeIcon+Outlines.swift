// Generated from the Lucide icon set (https://lucide.dev) and three icons drawn on its grid
// for Gauge. Do not edit by hand.
//
// Lucide is licensed under the ISC License:
//
// Copyright (c) 2026 Lucide Icons and Contributors
//
// Permission to use, copy, modify, and/or distribute this software for any purpose with or
// without fee is hereby granted, provided that the above copyright notice and this permission
// notice appear in all copies.
//
// THE SOFTWARE IS PROVIDED "AS IS" AND THE AUTHOR DISCLAIMS ALL WARRANTIES WITH REGARD TO THIS
// SOFTWARE INCLUDING ALL IMPLIED WARRANTIES OF MERCHANTABILITY AND FITNESS. IN NO EVENT SHALL
// THE AUTHOR BE LIABLE FOR ANY SPECIAL, DIRECT, INDIRECT, OR CONSEQUENTIAL DAMAGES OR ANY
// DAMAGES WHATSOEVER RESULTING FROM LOSS OF USE, DATA OR PROFITS, WHETHER IN AN ACTION OF
// CONTRACT, NEGLIGENCE OR OTHER TORTIOUS ACTION, ARISING OUT OF OR IN CONNECTION WITH THE USE OR
// PERFORMANCE OF THIS SOFTWARE.
//
// Some of Lucide's icons, among them "clock", "headphones" and "info", are derived from the Feather
// project, under the MIT License:
// Copyright (c) 2013-present Cole Bemis. Permission is hereby granted, free of charge, to any
// person obtaining a copy of this software and associated documentation files (the "Software"),
// to deal in the Software without restriction, including without limitation the rights to use,
// copy, modify, merge, publish, distribute, sublicense, and/or sell copies of the Software, and
// to permit persons to whom the Software is furnished to do so, subject to the following
// conditions: The above copyright notice and this permission notice shall be included in all
// copies or substantial portions of the Software. THE SOFTWARE IS PROVIDED "AS IS", WITHOUT
// WARRANTY OF ANY KIND, EXPRESS OR IMPLIED, INCLUDING BUT NOT LIMITED TO THE WARRANTIES OF
// MERCHANTABILITY, FITNESS FOR A PARTICULAR PURPOSE AND NONINFRINGEMENT. IN NO EVENT SHALL THE
// AUTHORS OR COPYRIGHT HOLDERS BE LIABLE FOR ANY CLAIM, DAMAGES OR OTHER LIABILITY, WHETHER IN
// AN ACTION OF CONTRACT, TORT OR OTHERWISE, ARISING FROM, OUT OF OR IN CONNECTION WITH THE
// SOFTWARE OR THE USE OR OTHER DEALINGS IN THE SOFTWARE.

extension GaugeIcon {
    /// Every Gauge icon's outline on Lucide's 24-unit grid, stroked at 1.5 units.
    static let outlines: [String: [Command]] = [
        // cpu
        "gauge.cpu": [
            .move(12, 20), .line(12, 22), .move(12, 2), .line(12, 4), .move(17, 20), .line(17, 22), .move(17, 2),
            .line(17, 4), .move(2, 12), .line(4, 12), .move(2, 17), .line(4, 17), .move(2, 7), .line(4, 7),
            .move(20, 12), .line(22, 12), .move(20, 17), .line(22, 17), .move(20, 7), .line(22, 7), .move(7, 20),
            .line(7, 22), .move(7, 2), .line(7, 4), .move(6, 4), .line(18, 4), .curve(19.105, 4, 20, 4.895, 20, 6),
            .line(20, 18), .curve(20, 19.105, 19.105, 20, 18, 20), .line(6, 20), .curve(4.895, 20, 4, 19.105, 4, 18),
            .line(4, 6), .curve(4, 4.895, 4.895, 4, 6, 4), .close, .move(9, 8), .line(15, 8),
            .curve(15.552, 8, 16, 8.448, 16, 9), .line(16, 15), .curve(16, 15.552, 15.552, 16, 15, 16), .line(9, 16),
            .curve(8.448, 16, 8, 15.552, 8, 15), .line(8, 9), .curve(8, 8.448, 8.448, 8, 9, 8), .close,
        ],
        // gpu
        "gauge.gpu": [
            .move(2, 17), .line(20, 17), .curve(21.105, 17, 22, 16.105, 22, 15), .line(22, 7),
            .curve(22, 5.895, 21.105, 5, 20, 5), .line(2, 5), .move(2, 21), .line(2, 3), .move(7, 17), .line(7, 20),
            .curve(7, 20.552, 7.448, 21, 8, 21), .line(13, 21), .curve(13.552, 21, 14, 20.552, 14, 20), .line(14, 17),
            .move(14, 11), .curve(14, 12.105, 14.895, 13, 16, 13), .curve(17.105, 13, 18, 12.105, 18, 11),
            .curve(18, 9.895, 17.105, 9, 16, 9), .curve(14.895, 9, 14, 9.895, 14, 11), .close, .move(6, 11),
            .curve(6, 12.105, 6.895, 13, 8, 13), .curve(9.105, 13, 10, 12.105, 10, 11),
            .curve(10, 9.895, 9.105, 9, 8, 9), .curve(6.895, 9, 6, 9.895, 6, 11), .close,
        ],
        // activity
        "gauge.load": [
            .move(22, 12), .line(19.52, 12), .curve(18.622, 11.998, 17.833, 12.595, 17.59, 13.46), .line(15.24, 21.82),
            .curve(15.209, 21.927, 15.111, 22, 15, 22), .curve(14.889, 22, 14.791, 21.927, 14.76, 21.82),
            .line(9.24, 2.18), .curve(9.209, 2.073, 9.111, 2, 9, 2), .curve(8.889, 2, 8.791, 2.073, 8.76, 2.18),
            .line(6.41, 10.54), .curve(6.168, 11.401, 5.384, 11.997, 4.49, 12), .line(2, 12),
        ],
        // memory-stick
        "gauge.memory": [
            .move(12, 12), .line(12, 10), .move(12, 18), .line(12, 16), .move(16, 12), .line(16, 10), .move(16, 18),
            .line(16, 16), .move(2, 11), .line(3.5, 11), .move(20, 18), .line(20, 16), .move(20.5, 11), .line(22, 11),
            .move(4, 18), .line(4, 16), .move(8, 12), .line(8, 10), .move(8, 18), .line(8, 16), .move(4, 6),
            .line(20, 6), .curve(21.105, 6, 22, 6.895, 22, 8), .line(22, 14), .curve(22, 15.105, 21.105, 16, 20, 16),
            .line(4, 16), .curve(2.895, 16, 2, 15.105, 2, 14), .line(2, 8), .curve(2, 6.895, 2.895, 6, 4, 6), .close,
        ],
        // custom: memory module with in and out arrows (Lucide grid and stroke)
        "gauge.memory.pages": [
            .move(8, 2), .line(8, 10), .move(5, 7), .line(8, 10), .line(11, 7), .move(16, 10), .line(16, 2),
            .move(13, 5), .line(16, 2), .line(19, 5), .move(3, 13), .line(21, 13),
            .curve(21.552, 13, 22, 13.448, 22, 14), .line(22, 19), .curve(22, 19.552, 21.552, 20, 21, 20), .line(3, 20),
            .curve(2.448, 20, 2, 19.552, 2, 19), .line(2, 14), .curve(2, 13.448, 2.448, 13, 3, 13), .close,
            .move(6, 16.5), .line(9, 16.5), .move(10.5, 16.5), .line(13.5, 16.5), .move(15, 16.5), .line(18, 16.5),
            .move(6, 20), .line(6, 22), .move(10, 20), .line(10, 22), .move(14, 20), .line(14, 22), .move(18, 20),
            .line(18, 22),
        ],
        // thermometer
        "gauge.temperature": [
            .move(14, 4), .line(14, 14.54), .curve(15.568, 15.445, 16.332, 17.291, 15.864, 19.039),
            .curve(15.395, 20.788, 13.81, 22.004, 12, 22.004), .curve(10.19, 22.004, 8.605, 20.788, 8.136, 19.039),
            .curve(7.668, 17.291, 8.432, 15.445, 10, 14.54), .line(10, 4), .curve(10, 2.895, 10.895, 2, 12, 2),
            .curve(13.105, 2, 14, 2.895, 14, 4), .close,
        ],
        // fan
        "gauge.fans": [
            .move(10.827, 16.379), .curve(8.686, 17.461, 6.11, 17.183, 4.249, 15.671),
            .curve(2.387, 14.159, 1.588, 11.694, 2.209, 9.377), .line(7.621, 10.827),
            .curve(6.539, 8.686, 6.817, 6.11, 8.329, 4.249), .curve(9.841, 2.387, 12.306, 1.588, 14.623, 2.209),
            .line(13.173, 7.621), .curve(15.314, 6.539, 17.89, 6.817, 19.751, 8.329),
            .curve(21.613, 9.841, 22.412, 12.306, 21.791, 14.623), .line(16.379, 13.173),
            .curve(17.461, 15.314, 17.183, 17.89, 15.671, 19.751),
            .curve(14.159, 21.613, 11.694, 22.412, 9.377, 21.791), .line(10.827, 16.379), .close, .move(12, 12),
            .line(12, 12.01),
        ],
        // arrow-down-up
        "gauge.network": [
            .move(3, 16), .line(7, 20), .line(11, 16), .move(7, 20), .line(7, 4), .move(21, 8), .line(17, 4),
            .line(13, 8), .move(17, 4), .line(17, 20),
        ],
        // shield-check
        "gauge.vpn": [
            .move(20, 13), .curve(20, 18, 16.5, 20.5, 12.34, 21.95),
            .curve(12.122, 22.024, 11.886, 22.02, 11.67, 21.94), .curve(7.5, 20.5, 4, 18, 4, 13), .line(4, 6),
            .curve(4, 5.448, 4.448, 5, 5, 5), .curve(7, 5, 9.5, 3.8, 11.24, 2.28),
            .curve(11.678, 1.906, 12.322, 1.906, 12.76, 2.28), .curve(14.51, 3.81, 17, 5, 19, 5),
            .curve(19.552, 5, 20, 5.448, 20, 6), .close, .move(9, 12), .line(11, 14), .line(15, 10),
        ],
        // shield-off
        "gauge.vpn.off": [
            .move(2, 2), .line(22, 22), .move(5, 5), .curve(4.448, 5, 4, 5.448, 4, 6), .line(4, 13),
            .curve(4, 18, 7.5, 20.5, 11.67, 21.94), .curve(11.886, 22.02, 12.122, 22.024, 12.34, 21.95),
            .curve(14.69, 21.13, 16.82, 19.98, 18.24, 18.24), .move(9.309, 3.652),
            .curve(9.995, 3.258, 10.642, 2.799, 11.24, 2.28), .curve(11.678, 1.906, 12.322, 1.906, 12.76, 2.28),
            .curve(14.51, 3.81, 17, 5, 19, 5), .curve(19.552, 5, 20, 5.448, 20, 6), .line(20, 13),
            .curve(20.001, 13.423, 19.974, 13.845, 19.92, 14.264),
        ],
        // flag
        "gauge.country": [
            .move(4, 22), .line(4, 4), .curve(4, 3.685, 4.148, 3.389, 4.4, 3.2), .curve(5.439, 2.421, 6.702, 2, 8, 2),
            .curve(11, 2, 13, 4, 15.333, 4), .curve(16.666, 4, 17.689, 3.733, 18.4, 3.2),
            .curve(18.703, 2.973, 19.108, 2.936, 19.447, 3.106), .curve(19.786, 3.275, 20, 3.621, 20, 4), .line(20, 14),
            .curve(20, 14.315, 19.852, 14.611, 19.6, 14.8), .curve(18.561, 15.579, 17.298, 16, 16, 16),
            .curve(13, 16, 11, 14, 8, 14), .curve(6.524, 14, 5.1, 14.544, 4, 15.528),
        ],
        // hard-drive
        "gauge.disk": [
            .move(10, 16), .line(10.01, 16), .move(2.212, 11.577), .curve(2.073, 11.855, 2, 12.162, 2, 12.473),
            .line(2, 18), .curve(2, 19.105, 2.895, 20, 4, 20), .line(20, 20), .curve(21.105, 20, 22, 19.105, 22, 18),
            .line(22, 12.473), .curve(22, 12.162, 21.927, 11.855, 21.788, 11.577), .line(18.55, 5.11),
            .curve(18.212, 4.43, 17.519, 4, 16.76, 4), .line(7.24, 4), .curve(6.481, 4, 5.788, 4.43, 5.45, 5.11),
            .close, .move(21.946, 12.013), .line(2.054, 12.013), .move(6, 16), .line(6.01, 16),
        ],
        // custom: drive with an eject mark (Lucide grid and stroke)
        "gauge.disk.volume": [
            .move(12, 2), .line(7.5, 7.5), .line(16.5, 7.5), .close, .move(7.5, 11), .line(16.5, 11), .move(4, 14),
            .line(20, 14), .curve(21.105, 14, 22, 14.895, 22, 16), .line(22, 20),
            .curve(22, 21.105, 21.105, 22, 20, 22), .line(4, 22), .curve(2.895, 22, 2, 21.105, 2, 20), .line(2, 16),
            .curve(2, 14.895, 2.895, 14, 4, 14), .close, .move(6, 18), .line(6.01, 18), .move(10, 18), .line(10.01, 18),
        ],
        // custom: drive with read and write arrows (Lucide grid and stroke)
        "gauge.disk.activity": [
            .move(8, 2), .line(8, 10), .move(5, 7), .line(8, 10), .line(11, 7), .move(16, 10), .line(16, 2),
            .move(13, 5), .line(16, 2), .line(19, 5), .move(4, 14), .line(20, 14),
            .curve(21.105, 14, 22, 14.895, 22, 16), .line(22, 20), .curve(22, 21.105, 21.105, 22, 20, 22), .line(4, 22),
            .curve(2.895, 22, 2, 21.105, 2, 20), .line(2, 16), .curve(2, 14.895, 2.895, 14, 4, 14), .close,
            .move(6, 18), .line(6.01, 18), .move(10, 18), .line(10.01, 18),
        ],
        // layout-dashboard
        "gauge.combined": [
            .move(4, 3), .line(9, 3), .curve(9.552, 3, 10, 3.448, 10, 4), .line(10, 11),
            .curve(10, 11.552, 9.552, 12, 9, 12), .line(4, 12), .curve(3.448, 12, 3, 11.552, 3, 11), .line(3, 4),
            .curve(3, 3.448, 3.448, 3, 4, 3), .close, .move(15, 3), .line(20, 3), .curve(20.552, 3, 21, 3.448, 21, 4),
            .line(21, 7), .curve(21, 7.552, 20.552, 8, 20, 8), .line(15, 8), .curve(14.448, 8, 14, 7.552, 14, 7),
            .line(14, 4), .curve(14, 3.448, 14.448, 3, 15, 3), .close, .move(15, 12), .line(20, 12),
            .curve(20.552, 12, 21, 12.448, 21, 13), .line(21, 20), .curve(21, 20.552, 20.552, 21, 20, 21),
            .line(15, 21), .curve(14.448, 21, 14, 20.552, 14, 20), .line(14, 13),
            .curve(14, 12.448, 14.448, 12, 15, 12), .close, .move(4, 16), .line(9, 16),
            .curve(9.552, 16, 10, 16.448, 10, 17), .line(10, 20), .curve(10, 20.552, 9.552, 21, 9, 21), .line(4, 21),
            .curve(3.448, 21, 3, 20.552, 3, 20), .line(3, 17), .curve(3, 16.448, 3.448, 16, 4, 16), .close,
        ],
        // battery-full
        "gauge.battery.full": [
            .move(10, 10), .line(10, 14), .move(14, 10), .line(14, 14), .move(22, 14), .line(22, 10), .move(6, 10),
            .line(6, 14), .move(4, 6), .line(16, 6), .curve(17.105, 6, 18, 6.895, 18, 8), .line(18, 16),
            .curve(18, 17.105, 17.105, 18, 16, 18), .line(4, 18), .curve(2.895, 18, 2, 17.105, 2, 16), .line(2, 8),
            .curve(2, 6.895, 2.895, 6, 4, 6), .close,
        ],
        // battery-medium
        "gauge.battery.half": [
            .move(10, 14), .line(10, 10), .move(22, 14), .line(22, 10), .move(6, 14), .line(6, 10), .move(4, 6),
            .line(16, 6), .curve(17.105, 6, 18, 6.895, 18, 8), .line(18, 16), .curve(18, 17.105, 17.105, 18, 16, 18),
            .line(4, 18), .curve(2.895, 18, 2, 17.105, 2, 16), .line(2, 8), .curve(2, 6.895, 2.895, 6, 4, 6), .close,
        ],
        // battery-low
        "gauge.battery.low": [
            .move(22, 14), .line(22, 10), .move(6, 14), .line(6, 10), .move(4, 6), .line(16, 6),
            .curve(17.105, 6, 18, 6.895, 18, 8), .line(18, 16), .curve(18, 17.105, 17.105, 18, 16, 18), .line(4, 18),
            .curve(2.895, 18, 2, 17.105, 2, 16), .line(2, 8), .curve(2, 6.895, 2.895, 6, 4, 6), .close,
        ],
        // battery-charging
        "gauge.battery.charging": [
            .move(11, 7), .line(8, 12), .line(12, 12), .line(9, 17), .move(14.856, 6), .line(16, 6),
            .curve(17.105, 6, 18, 6.895, 18, 8), .line(18, 16), .curve(18, 17.105, 17.105, 18, 16, 18),
            .line(13.065, 18), .move(22, 14), .line(22, 10), .move(5.14, 18), .line(4, 18),
            .curve(2.895, 18, 2, 17.105, 2, 16), .line(2, 8), .curve(2, 6.895, 2.895, 6, 4, 6), .line(6.936, 6),
        ],
        // plug
        "gauge.battery.plugged": [
            .move(12, 22), .line(12, 17), .move(15, 8), .line(15, 2), .move(17, 8), .curve(17.552, 8, 18, 8.448, 18, 9),
            .line(18, 13), .curve(18, 15.209, 16.209, 17, 14, 17), .line(10, 17), .curve(7.791, 17, 6, 15.209, 6, 13),
            .line(6, 9), .curve(6, 8.448, 6.448, 8, 7, 8), .close, .move(9, 8), .line(9, 2),
        ],
        // clock
        "gauge.clock": [
            .move(2, 12), .curve(2, 17.523, 6.477, 22, 12, 22), .curve(17.523, 22, 22, 17.523, 22, 12),
            .curve(22, 6.477, 17.523, 2, 12, 2), .curve(6.477, 2, 2, 6.477, 2, 12), .close, .move(12, 6),
            .line(12, 12), .line(16, 14),
        ],
        // headphones
        "gauge.bluetooth": [
            .move(3, 14), .line(6, 14), .curve(7.105, 14, 8, 14.895, 8, 16), .line(8, 19),
            .curve(8, 20.105, 7.105, 21, 6, 21), .line(5, 21), .curve(3.895, 21, 3, 20.105, 3, 19), .line(3, 12),
            .curve(3, 7.029, 7.029, 3, 12, 3), .curve(16.971, 3, 21, 7.029, 21, 12), .line(21, 19),
            .curve(21, 20.105, 20.105, 21, 19, 21), .line(18, 21), .curve(16.895, 21, 16, 20.105, 16, 19),
            .line(16, 16), .curve(16, 14.895, 16.895, 14, 18, 14), .line(21, 14),
        ],
        // settings
        "gauge.general": [
            .move(9.671, 4.136), .curve(9.785, 2.935, 10.794, 2.017, 12, 2.017),
            .curve(13.207, 2.017, 14.216, 2.935, 14.33, 4.136), .curve(14.397, 4.896, 14.831, 5.575, 15.491, 5.957),
            .curve(16.152, 6.338, 16.957, 6.373, 17.649, 6.051), .curve(18.745, 5.553, 20.04, 5.969, 20.643, 7.011),
            .curve(21.245, 8.054, 20.958, 9.383, 19.979, 10.084),
            .curve(19.355, 10.522, 18.983, 11.237, 18.983, 11.999),
            .curve(18.983, 12.762, 19.355, 13.477, 19.979, 13.915),
            .curve(20.958, 14.616, 21.245, 15.945, 20.643, 16.988),
            .curve(20.04, 18.03, 18.745, 18.446, 17.649, 17.948),
            .curve(16.957, 17.626, 16.152, 17.661, 15.491, 18.042),
            .curve(14.831, 18.424, 14.397, 19.103, 14.33, 19.863),
            .curve(14.216, 21.064, 13.207, 21.982, 12.001, 21.982),
            .curve(10.794, 21.982, 9.785, 21.064, 9.671, 19.863), .curve(9.604, 19.103, 9.17, 18.423, 8.509, 18.042),
            .curve(7.848, 17.66, 7.043, 17.625, 6.351, 17.948), .curve(5.255, 18.446, 3.96, 18.03, 3.357, 16.988),
            .curve(2.755, 15.945, 3.042, 14.616, 4.021, 13.915), .curve(4.645, 13.477, 5.017, 12.762, 5.017, 11.999),
            .curve(5.017, 11.237, 4.645, 10.522, 4.021, 10.084), .curve(3.044, 9.383, 2.757, 8.054, 3.359, 7.013),
            .curve(3.961, 5.971, 5.254, 5.555, 6.35, 6.051), .curve(7.042, 6.373, 7.847, 6.338, 8.508, 5.957),
            .curve(9.168, 5.575, 9.602, 4.896, 9.669, 4.136), .move(9, 12), .curve(9, 13.657, 10.343, 15, 12, 15),
            .curve(13.657, 15, 15, 13.657, 15, 12), .curve(15, 10.343, 13.657, 9, 12, 9),
            .curve(10.343, 9, 9, 10.343, 9, 12), .close,
        ],
        // info
        "gauge.about": [
            .move(2, 12), .curve(2, 17.523, 6.477, 22, 12, 22), .curve(17.523, 22, 22, 17.523, 22, 12),
            .curve(22, 6.477, 17.523, 2, 12, 2), .curve(6.477, 2, 2, 6.477, 2, 12), .close, .move(12, 16),
            .line(12, 12), .move(12, 8), .line(12.01, 8),
        ],
        // gauge
        "gauge.app": [
            .move(12, 14), .line(16, 10), .move(3.34, 19), .curve(0.913, 14.797, 1.854, 9.459, 5.572, 6.339),
            .curve(9.29, 3.22, 14.71, 3.22, 18.428, 6.339), .curve(22.146, 9.459, 23.087, 14.797, 20.66, 19),
        ],
    ]
}
