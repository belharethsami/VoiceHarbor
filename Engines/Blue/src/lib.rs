use anyhow::{Context, Result, bail};
use blue_rs::{
    BlueTts, PrecisionSetting, SynthesisOptions, VoiceStyle,
    phonemize::{Language, Phonemizer},
};
use std::ffi::{CStr, CString, c_char};
use std::path::Path;
use std::ptr;

fn synthesize(directory: &Path, text: &str, language: &str, voice: &str) -> Result<Vec<u8>> {
    let language = Language::try_from(language)?;
    if text.trim().is_empty() || text.chars().count() > 2_000 {
        bail!("Enter between 1 and 2,000 characters.");
    }
    if voice.is_empty()
        || voice.len() > 240
        || voice == "."
        || voice == ".."
        || voice.contains(['/', '\\'])
        || voice.chars().any(char::is_control)
    {
        bail!("Invalid BlueTTS voice name.");
    }
    let hebrew = directory.join("frontend/renikud/model.onnx");
    let dictionaries = directory.join("frontend/polyg2p_data");
    let with_hebrew = matches!(language, Language::Hebrew);
    let has_dictionaries = blue_rs::phonemize::POLYG2P_DATA_FILES
        .iter()
        .all(|name| dictionaries.join(name).is_file());
    if !with_hebrew && !has_dictionaries {
        bail!("The BlueTTS pronunciation dictionaries for this language are missing.");
    }
    let mut frontend = Phonemizer::open(
        with_hebrew.then_some(hebrew.as_path()),
        has_dictionaries.then_some(dictionaries.as_path()),
        language,
    )?;
    frontend.set_bot_rules(false);
    let phonemes = frontend.phonemize_lang(text, language)?;
    // Release the large G2P session before allocating acoustic models on the phone.
    drop(frontend);
    let graphs = directory.join("onnx");
    let precision = if graphs.join("vector_estimator.int8.onnx").is_file() {
        PrecisionSetting::Int8
    } else {
        PrecisionSetting::Fp32
    };
    let mut tts = BlueTts::open_mobile(&graphs, precision)?;
    let voice = VoiceStyle::from_json(directory.join("voices").join(format!("{voice}.json")))?;
    let samples = tts.create(
        &phonemes,
        &voice,
        SynthesisOptions {
            lang: language.code().into(),
            ..Default::default()
        },
    )?;
    if samples.is_empty() || samples.iter().any(|v| !v.is_finite()) {
        bail!("The model returned no usable speech.");
    }
    pcm_wave(&samples, tts.sample_rate())
}

fn pcm_wave(samples: &[f32], rate: u32) -> Result<Vec<u8>> {
    let size = u32::try_from(samples.len().checked_mul(2).context("Audio too long")?)?;
    let riff_size = size.checked_add(36).context("Audio too long")?;
    let mut wav = Vec::with_capacity(size as usize + 44);
    wav.extend(b"RIFF");
    wav.extend(riff_size.to_le_bytes());
    wav.extend(b"WAVEfmt ");
    wav.extend(16_u32.to_le_bytes());
    wav.extend(1_u16.to_le_bytes()); // linear PCM
    wav.extend(1_u16.to_le_bytes()); // mono
    wav.extend(rate.to_le_bytes());
    wav.extend((rate * 2).to_le_bytes());
    wav.extend(2_u16.to_le_bytes());
    wav.extend(16_u16.to_le_bytes());
    wav.extend(b"data");
    wav.extend(size.to_le_bytes());
    for sample in samples {
        wav.extend(((sample.clamp(-1.0, 1.0) * i16::MAX as f32).round() as i16).to_le_bytes());
    }
    Ok(wav)
}

// The caller supplies valid, NUL-terminated strings and writable output slots.
// On success, release the WAV buffer with vh_blue_free_audio. On failure,
// release the UTF-8 error message with vh_blue_free_error.
#[unsafe(no_mangle)]
pub unsafe extern "C" fn vh_blue_render(
    directory: *const c_char,
    text: *const c_char,
    language: *const c_char,
    voice: *const c_char,
    out: *mut *mut u8,
    len: *mut usize,
) -> *mut c_char {
    unsafe {
        *out = ptr::null_mut();
        *len = 0;
    }
    let result = std::panic::catch_unwind(|| -> Result<Vec<u8>> {
        let directory = unsafe { CStr::from_ptr(directory) }.to_str()?;
        let text = unsafe { CStr::from_ptr(text) }.to_str()?;
        let language = unsafe { CStr::from_ptr(language) }.to_str()?;
        let voice = unsafe { CStr::from_ptr(voice) }.to_str()?;
        synthesize(Path::new(directory), text, language, voice)
    })
    .unwrap_or_else(|_| {
        Err(anyhow::anyhow!(
            "The speech engine could not read this model."
        ))
    });
    match result {
        Ok(wav) => {
            let buffer = wav.into_boxed_slice();
            unsafe {
                *len = buffer.len();
                *out = Box::into_raw(buffer) as *mut u8;
            }
            ptr::null_mut()
        }
        Err(e) => CString::new(format!("{e:#}").replace('\0', " "))
            .unwrap()
            .into_raw(),
    }
}

#[unsafe(no_mangle)]
pub unsafe extern "C" fn vh_blue_free_audio(data: *mut u8, len: usize) {
    if !data.is_null() {
        unsafe {
            drop(Box::from_raw(ptr::slice_from_raw_parts_mut(data, len)));
        }
    }
}

#[unsafe(no_mangle)]
pub unsafe extern "C" fn vh_blue_free_error(error: *mut c_char) {
    if !error.is_null() {
        unsafe {
            drop(CString::from_raw(error));
        }
    }
}
