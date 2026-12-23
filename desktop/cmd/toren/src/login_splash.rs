//! `toren login-splash`: the logo between the login screen and the desktop.
//!
//! The login screen's compositor is gone about two seconds before the desktop's
//! draws, and greetd leaves the VT in text mode in between. toren-session runs
//! this first: the VT goes to graphics mode, where the kernel draws no text, and
//! the boot logo is painted on the console framebuffer. The compositor then takes
//! the display over. `--off` gives the console back when no compositor did.

use std::fs::{File, OpenOptions};
use std::io;
use std::os::fd::AsRawFd;
use std::os::unix::fs::FileExt;

use crate::helpers::{EXIT_FAIL, EXIT_OK, EXIT_USAGE};

pub const LOGIN_SPLASH_USAGE: &str = "Usage: toren login-splash [--off]\n\n\
Used by toren-session. Shows only the logo on the console it runs on until a\n\
compositor starts; --off returns that console to text. Does nothing elsewhere.\n";

const LOGO: &[u8] = include_bytes!("../../../../system/plymouth/toren/logo.png");

const KDSETMODE: libc::Ioctl = 0x4B3A;
const KD_TEXT: libc::c_ulong = 0;
const KD_GRAPHICS: libc::c_ulong = 1;
const FBIOGET_VSCREENINFO: libc::Ioctl = 0x4600;
const FBIOGET_FSCREENINFO: libc::Ioctl = 0x4602;

/// struct fb_fix_screeninfo, linux/fb.h
#[repr(C)]
struct FbFix {
    id: [u8; 16],
    smem_start: libc::c_ulong,
    smem_len: u32,
    kind: u32,
    kind_aux: u32,
    visual: u32,
    pan: [u16; 3],
    line_length: u32,
    mmio_start: libc::c_ulong,
    mmio_len: u32,
    accel: u32,
    capabilities: u16,
    reserved: [u16; 2],
}

/// What is needed to place a pixel on a 32-bit framebuffer.
#[derive(Clone, Copy, Debug)]
pub struct Screen {
    pub width: usize,
    pub height: usize,
    /// Bytes from one row to the next.
    pub stride: usize,
    /// Bit positions of red, green and blue.
    pub shifts: [u32; 3],
}

pub fn toren_login_splash(args: &[String]) -> i32 {
    let mode = match args {
        [] => KD_GRAPHICS,
        [flag] if flag == "--off" => KD_TEXT,
        _ => {
            eprint!("{LOGIN_SPLASH_USAGE}");
            return EXIT_USAGE;
        }
    };
    // The controlling terminal, not stdout: that is the session's log. Anything
    // but a VT refuses the mode, so this never paints over a running desktop.
    let set = OpenOptions::new()
        .read(true)
        .write(true)
        .open("/dev/tty")
        .and_then(|tty| ioctl_ok(unsafe { libc::ioctl(tty.as_raw_fd(), KDSETMODE, mode) }));
    if let Err(err) = set {
        eprintln!("toren login-splash: not on a console: {err}");
        return EXIT_FAIL;
    }
    if mode == KD_GRAPHICS {
        // Without the picture the screen still shows no text.
        if let Err(err) = paint() {
            eprintln!("toren login-splash: no logo: {err}");
        }
    }
    EXIT_OK
}

fn ioctl_ok(rc: libc::c_int) -> io::Result<()> {
    if rc < 0 {
        return Err(io::Error::last_os_error());
    }
    Ok(())
}

fn paint() -> io::Result<()> {
    let fb = OpenOptions::new().read(true).write(true).open("/dev/fb0")?;
    let (screen, start) = screen_of(&fb)?;
    let (side, logo) = logo()?;
    fb.write_all_at(&compose(&screen, side, &logo), start)
}

fn screen_of(fb: &File) -> io::Result<(Screen, u64)> {
    // struct fb_var_screeninfo is 40 32-bit words
    let mut var = [0u32; 40];
    let mut fix: FbFix = unsafe { std::mem::zeroed() };
    ioctl_ok(unsafe { libc::ioctl(fb.as_raw_fd(), FBIOGET_VSCREENINFO, var.as_mut_ptr()) })?;
    ioctl_ok(unsafe { libc::ioctl(fb.as_raw_fd(), FBIOGET_FSCREENINFO, &mut fix) })?;
    let screen = Screen {
        width: var[0] as usize,
        height: var[1] as usize,
        stride: fix.line_length as usize,
        shifts: [var[8], var[11], var[14]],
    };
    if var[6] != 32
        || screen.stride < screen.width * 4
        || screen.shifts.iter().any(|s| *s > 24)
        || [var[9], var[12], var[15]] != [8, 8, 8]
    {
        return Err(io::Error::other("unsupported framebuffer format"));
    }
    let start = var[5] as u64 * screen.stride as u64 + var[4] as u64 * 4;
    Ok((screen, start))
}

/// The logo as rows of RGBA; it is square.
fn logo() -> io::Result<(usize, Vec<u8>)> {
    let mut reader = png::Decoder::new(io::Cursor::new(LOGO))
        .read_info()
        .map_err(io::Error::other)?;
    let size = reader
        .output_buffer_size()
        .ok_or_else(|| io::Error::other("logo too large"))?;
    let mut pixels = vec![0; size];
    let info = reader.next_frame(&mut pixels).map_err(io::Error::other)?;
    if info.bit_depth != png::BitDepth::Eight || info.width != info.height {
        return Err(io::Error::other("the logo is not a square 8-bit picture"));
    }
    let rgba = match info.color_type {
        png::ColorType::Rgba => pixels,
        png::ColorType::GrayscaleAlpha => {
            pixels.chunks_exact(2).flat_map(|p| [p[0], p[0], p[0], p[1]]).collect()
        }
        _ => return Err(io::Error::other("the logo has no transparency")),
    };
    Ok((info.width as usize, rgba))
}

/// A black screen with the logo in the middle, as large as the boot splash
/// draws it: a fifth of the height, never enlarged.
pub fn compose(screen: &Screen, side: usize, rgba: &[u8]) -> Vec<u8> {
    let mut out = vec![0u8; screen.stride * screen.height];
    let shown = (screen.height / 5).min(side).min(screen.width);
    if shown == 0 {
        return out;
    }
    let (left, top) = ((screen.width - shown) / 2, (screen.height - shown) / 2);
    for y in 0..shown {
        for x in 0..shown {
            // Average the logo pixels this one covers, over black.
            let (y0, y1) = (y * side / shown, ((y + 1) * side).div_ceil(shown));
            let (x0, x1) = (x * side / shown, ((x + 1) * side).div_ceil(shown));
            let mut sum = [0u64; 3];
            for sy in y0..y1 {
                for sx in x0..x1 {
                    let p = &rgba[(sy * side + sx) * 4..][..4];
                    for c in 0..3 {
                        sum[c] += p[c] as u64 * p[3] as u64;
                    }
                }
            }
            let covered = ((y1 - y0) * (x1 - x0) * 255) as u64;
            let mut pixel = 0u32;
            for c in 0..3 {
                pixel |= ((sum[c] / covered) as u32) << screen.shifts[c];
            }
            let at = (top + y) * screen.stride + (left + x) * 4;
            out[at..at + 4].copy_from_slice(&pixel.to_ne_bytes());
        }
    }
    out
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn kernel_struct_has_the_kernels_size() {
        assert_eq!(std::mem::size_of::<FbFix>(), 80);
        assert_eq!(std::mem::offset_of!(FbFix, line_length), 48);
    }

    #[test]
    fn logo_is_centred_on_black_for_any_screen() {
        let (side, rgba) = logo().unwrap();
        for (width, height, pad) in [(1920, 1080, 0), (2560, 1600, 64), (800, 600, 0), (3, 4, 0)] {
            let screen = Screen {
                width,
                height,
                stride: width * 4 + pad,
                shifts: [16, 8, 0],
            };
            let out = compose(&screen, side, &rgba);
            assert_eq!(out.len(), screen.stride * height);
            let lit: Vec<(usize, usize)> = (0..height)
                .flat_map(|y| (0..width).map(move |x| (x, y)))
                .filter(|(x, y)| out[y * screen.stride + x * 4..][..4] != [0; 4])
                .collect();
            if height < 10 {
                continue;
            }
            let shown = (height / 5).min(side);
            let (left, top) = ((width - shown) / 2, (height - shown) / 2);
            assert!(lit.len() > shown * shown / 20, "{width}x{height}: no logo");
            assert!(lit.iter().all(|(x, y)| {
                (left..left + shown).contains(x) && (top..top + shown).contains(y)
            }));
        }
    }

    #[test]
    fn channels_go_where_the_framebuffer_wants_them() {
        let screen = Screen {
            width: 5,
            height: 5,
            stride: 20,
            shifts: [0, 8, 16],
        };
        let out = compose(&screen, 1, &[200, 100, 50, 255]);
        assert_eq!(out[2 * 20 + 2 * 4..][..4], (200u32 | 100 << 8 | 50 << 16).to_ne_bytes());
    }
}
