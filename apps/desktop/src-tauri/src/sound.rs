//! Lecture des sons, par `NSSound` sur Mac et par la sortie par défaut sur Windows ; choisir quoi jouer
//! revient à `merja-client`.

use merja_client::sound::Cue;
use tauri::AppHandle;

pub fn play(app: &AppHandle, cue: Cue) {
    // Un son qui ne part pas ne vaut pas une erreur à l'écran.
    if let Err(error) = app.run_on_main_thread(move || start(cue)) {
        tracing::warn!(%error, "a sound could not be played");
    }
}

#[cfg(target_os = "macos")]
fn start(cue: Cue) {
    use std::cell::RefCell;

    use objc2::AnyThread;
    use objc2::rc::Retained;
    use objc2_app_kit::NSSound;
    use objc2_foundation::NSData;

    thread_local! {
        /// Un son relâché s'arrête net : chacun est gardé jusqu'à sa fin.
        static PLAYING: RefCell<Vec<Retained<NSSound>>> = const { RefCell::new(Vec::new()) };
    }
    let data = NSData::with_bytes(cue.data);
    let Some(sound) = NSSound::initWithData(NSSound::alloc(), &data) else {
        return tracing::warn!(name = cue.name, "a sound could not be read");
    };
    sound.setVolume(cue.gain);
    let started = sound.play();
    PLAYING.with_borrow_mut(|playing| {
        playing.retain(|sound| sound.isPlaying());
        if started {
            playing.push(sound);
        }
    });
}

/// La sortie n'est ouverte que le temps du son : gardée ouverte, elle empêcherait Windows de se mettre en
/// veille, et ne suivrait pas un casque branché plus tard.
#[cfg(windows)]
fn start(cue: Cue) {
    use std::io::Cursor;

    use rodio::{Decoder, DeviceSinkBuilder, Player};

    let work = move || -> Result<(), Box<dyn std::error::Error>> {
        let sound = Decoder::new(Cursor::new(cue.data))?;
        let mut output = DeviceSinkBuilder::open_default_sink()?;
        output.log_on_drop(false);
        let player = Player::connect_new(output.mixer());
        player.set_volume(cue.gain);
        player.append(sound);
        player.sleep_until_end();
        Ok(())
    };
    std::thread::spawn(move || {
        if let Err(error) = work() {
            tracing::warn!(name = cue.name, %error, "a sound could not be played");
        }
    });
}
