//! Encoder requests and receiver capabilities. Wire codec IDs stay local to v1.
use crate::{image, media, Error, Result};

/// Failures from the three encoding APIs with an explicit codec request.
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum CodecError {
    /// An existing input, codec, packet or file operation failed.
    Native(Error),
    /// No requested codec is compatible with the input and receiver.
    CodecUnavailable,
    /// The chosen transform did not shorten its component as v1 requires.
    NoGain,
}

pub type CodecResult<T> = std::result::Result<T, CodecError>;

impl From<Error> for CodecError {
    fn from(error: Error) -> Self {
        Self::Native(error)
    }
}

impl CodecError {
    // Auto with all flags always permits Original. A selection error here
    // would indicate a bug in that invariant.
    pub(crate) fn for_auto(self) -> Error {
        match self {
            Self::Native(error) => error,
            Self::CodecUnavailable | Self::NoGain => Error::Internal,
        }
    }
}

/// Encoder preference. Only Auto allows a fallback to the original component.
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
#[repr(u32)]
pub enum Codec {
    Auto = 0,
    Original = 1,
    WebpLossless = 2,
    DeltaBrotli6 = 3,
    Brotli9 = 4,
    PngExact = 5,
    DeltaPcm = 6,
}

impl TryFrom<u32> for Codec {
    type Error = Error;

    fn try_from(value: u32) -> Result<Self> {
        match value {
            0 => Ok(Self::Auto),
            1 => Ok(Self::Original),
            2 => Ok(Self::WebpLossless),
            3 => Ok(Self::DeltaBrotli6),
            4 => Ok(Self::Brotli9),
            5 => Ok(Self::PngExact),
            6 => Ok(Self::DeltaPcm),
            _ => Err(Error::Unsupported),
        }
    }
}

/// Encodings accepted by the receiver. Combine flags with `|`.
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
#[repr(transparent)]
pub struct CodecSupport(u32);

impl CodecSupport {
    pub const NONE: Self = Self(0);
    pub const ORIGINAL: Self = Self(1);
    pub const WEBP_LOSSLESS: Self = Self(2);
    pub const DELTA_BROTLI6: Self = Self(4);
    pub const BROTLI9: Self = Self(8);
    pub const PNG_EXACT: Self = Self(16);
    pub const DELTA_PCM: Self = Self(32);
    pub const ALL: Self = Self(63);

    #[cfg(unix)]
    pub(crate) fn for_blocks(self) -> Self {
        Self(self.0 & (Self::ORIGINAL.0 | Self::BROTLI9.0))
    }

    pub const fn bits(self) -> u32 {
        self.0
    }

    pub const fn contains(self, flags: Self) -> bool {
        self.0 & flags.0 == flags.0
    }
}

impl TryFrom<u32> for CodecSupport {
    type Error = Error;

    fn try_from(bits: u32) -> Result<Self> {
        if bits & !Self::ALL.0 != 0 {
            return Err(Error::Unsupported);
        }
        Ok(Self(bits))
    }
}

impl std::ops::BitOr for CodecSupport {
    type Output = Self;

    fn bitor(self, rhs: Self) -> Self {
        Self(self.0 | rhs.0)
    }
}

/// Keep explicit requests separate from the automatic strategy.
/// Filter before reading tracks or decoding pixels.
pub(crate) struct Selection {
    allowed: CodecSupport,
    fast_brotli: bool,
    auto: bool,
}

impl Selection {
    pub fn new(
        kind: u32,
        has_audio: bool,
        codec: Codec,
        supported: CodecSupport,
    ) -> CodecResult<Self> {
        use CodecSupport as S;
        let compatible = S::ORIGINAL
            | match kind {
                1 => S::WEBP_LOSSLESS | S::DELTA_BROTLI6 | S::PNG_EXACT,
                7 => S::BROTLI9 | S::DELTA_PCM,
                0 | 2 | 4..=6 | 8 => S::BROTLI9,
                3 if has_audio => S::BROTLI9,
                3 => S::NONE,
                _ => return Err(Error::Unsupported.into()),
            };
        let request = match codec {
            Codec::Auto => S::ALL,
            Codec::Original => S::ORIGINAL,
            Codec::WebpLossless => S::WEBP_LOSSLESS,
            Codec::DeltaBrotli6 => S::DELTA_BROTLI6,
            Codec::Brotli9 => S::BROTLI9,
            Codec::PngExact => S::PNG_EXACT,
            Codec::DeltaPcm => S::DELTA_PCM,
        };
        let allowed = CodecSupport(compatible.0 & request.0 & supported.0);
        if allowed == S::NONE {
            return Err(CodecError::CodecUnavailable);
        }
        Ok(Self {
            allowed,
            auto: codec == Codec::Auto,
            // Raw, JPEG, HEIC, WebP, WAV and MOV share the standard Brotli decoder.
            // Keep level 9 for AAC (including side tracks) and explicit requests.
            fast_brotli: codec == Codec::Auto && matches!(kind, 0 | 4..=8),
        })
    }

    pub fn original_only(&self) -> bool {
        self.allowed == CodecSupport::ORIGINAL
    }

    /// None keeps the original bytes. A transform must shorten its component.
    pub fn encode(&self, input: &[u8]) -> CodecResult<Option<(u8, Vec<u8>)>> {
        if self.original_only() {
            return Ok(None);
        }
        let specialized = if self.allowed.contains(CodecSupport::PNG_EXACT) {
            crate::idot::compress(input)?.map(|bytes| (4, bytes))
        } else if self.allowed.contains(CodecSupport::DELTA_PCM) {
            crate::pcm::compress(
                input,
                self.auto && self.allowed.contains(CodecSupport::BROTLI9),
            )?
            .map(|bytes| (5, bytes))
        } else {
            None
        };
        let candidate = if specialized
            .as_ref()
            .is_some_and(|(_, bytes)| bytes.len() < input.len())
        {
            specialized
        } else if self.allowed.contains(CodecSupport::BROTLI9) {
            let bytes = if self.fast_brotli {
                media::compress_level(input, 5)?
            } else {
                media::compress(input)?
            };
            Some((3, bytes))
        } else if self.allowed.contains(CodecSupport::WEBP_LOSSLESS)
            || self.allowed.contains(CodecSupport::DELTA_BROTLI6)
        {
            image::compress(input, self.allowed)?.or(specialized)
        } else {
            specialized
        };
        match candidate {
            Some((wire, bytes)) if bytes.len() < input.len() => Ok(Some((wire, bytes))),
            _ if self.allowed.contains(CodecSupport::ORIGINAL) => Ok(None),
            Some(_) => Err(CodecError::NoGain),
            None => Err(CodecError::CodecUnavailable),
        }
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn default_brotli_effort_depends_on_media_and_explicit_requests_stay_at_nine() {
        let input: Vec<u8> = (0..32768)
            .map(|i| ((i * 13 + i / 37) % 251) as u8)
            .collect();
        let five = media::compress_level(&input, 5).unwrap();
        let nine = media::compress_level(&input, 9).unwrap();
        assert_ne!(five, nine);
        for kind in std::iter::once(0).chain(2..=8) {
            for supported in [CodecSupport::ALL, CodecSupport::BROTLI9] {
                for codec in [Codec::Auto, Codec::Brotli9] {
                    let selection = Selection::new(kind, kind == 3, codec, supported).unwrap();
                    let (wire, bytes) = selection.encode(&input).unwrap().unwrap();
                    assert_eq!(wire, 3);
                    let expected = if codec == Codec::Auto && (kind == 0 || kind >= 4) {
                        &five
                    } else {
                        &nine
                    };
                    assert_eq!(&bytes, expected);
                    assert_eq!(media::decompress(&bytes, input.len()).unwrap(), input);
                }
            }
        }
    }
}
