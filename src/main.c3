import chip3;
import sdl3;
import std::io;

struct VideoInfo {
	SdlSurface* surface;
	SdlTexture* texture;
	SdlRenderer* renderer;
	void* pixels;
	int width;
	int height;
	int pitch;
}

enum MachineState { UNDEFINED, INIT, RUNNING, PAUSED, STEP, WAIT, FINISHED }

// Globals
const uint TARGET_FPS = 60;
const double FRAME_TARGET_MS = 1000.0 / TARGET_FPS; // ~16.66ms per frame
MachineState machineState = MachineState.UNDEFINED;
uint pixelInk = 0x00000000; // Black
uint pixelPaper = 0x0e0e0e0e ; // White

// Handles keyboard events.
fn MachineState handleEvent(SdlEvent event)
{
  //MachineState state = RUNNING;

  if (event.type == SdlEventType.QUIT) {
    machineState = FINISHED;
  } else if (event.type == SdlEventType.KEY_DOWN) {
    switch (event.key.key) {
      case SdlKeycode.KEY_0:
        chip3::keyPressed = 0;
      case SdlKeycode.KEY_1:
        chip3::keyPressed = 1;
      case SdlKeycode.KEY_2:
        chip3::keyPressed = 2;
      case SdlKeycode.KEY_3:
        chip3::keyPressed = 3;
      case SdlKeycode.KEY_4:
        chip3::keyPressed = 4;
      case SdlKeycode.KEY_5:
        chip3::keyPressed = 5;
      case SdlKeycode.KEY_6:
        chip3::keyPressed = 6;
      case SdlKeycode.KEY_7:
        chip3::keyPressed = 7;
      case SdlKeycode.KEY_8:
        chip3::keyPressed = 8;
      case SdlKeycode.KEY_9:
        chip3::keyPressed = 9;
      case SdlKeycode.KEY_A:
        chip3::keyPressed = 0xa;
      case SdlKeycode.KEY_B:
        chip3::keyPressed = 0xb;
      case SdlKeycode.KEY_C:
        chip3::keyPressed = 0xc;
      case SdlKeycode.KEY_D:
        chip3::keyPressed = 0xd;
      case SdlKeycode.KEY_E:
        chip3::keyPressed = 0xe;
      case SdlKeycode.KEY_F:
        chip3::keyPressed = 0xf;
    }
  } else if (event.type == SdlEventType.KEY_UP) {
    switch (event.key.key) {
      case SdlKeycode.KEY_F2:
        machineState = INIT;
      case SdlKeycode.KEY_F6:
        machineState = STEP;
      case SdlKeycode.KEY_F5:
        if (machineState == WAIT)  machineState = RUNNING;
      case SdlKeycode.KEY_0:
      case SdlKeycode.KEY_1:
      case SdlKeycode.KEY_2:
      case SdlKeycode.KEY_3:
      case SdlKeycode.KEY_4:
      case SdlKeycode.KEY_5:
      case SdlKeycode.KEY_6:
      case SdlKeycode.KEY_7:
      case SdlKeycode.KEY_8:
      case SdlKeycode.KEY_9:
      case SdlKeycode.KEY_A:
      case SdlKeycode.KEY_B:
      case SdlKeycode.KEY_C:
      case SdlKeycode.KEY_D:
      case SdlKeycode.KEY_E:
      case SdlKeycode.KEY_F:
        chip3::keyPressed = 0xff;
      case SdlKeycode.KEY_ESCAPE: {
        if (machineState != PAUSED) {
          io::printn(">>> Emulation paused <<<");
          machineState = PAUSED;
        } else {
          io::printn("<<< Emulation resumed >>>");
          machineState = RUNNING;
        }
      }
    }
  }

  return machineState;
}

fn void parseArgs(String[] args) {
	if (args.len <= 1) return;

  	foreach (String arg:  args) {
     	switch (arg) {
     		case "--shiftUsingVY":
     			chip3::shiftUsingVY = true;
        		io::printn(">> Shift using VY enabled");
            case "--incrementIOnLD":
     			chip3::incrementIOnLD = true;
        		io::printn(">> Increment I on LD enabled");
     	}
    }
}

fn int main(String[] args) {
  @pool() {
  	VideoInfo video_info;
  	video_info.width = chip3::DISPLAY_WIDTH;
  	video_info.height = chip3::DISPLAY_HEIGHT;
  	video_info.pixels = null;

 	// Init SDL properties
	SdlInitFlags flags;
	flags.video  = true;
	flags.events = true;

	if (!sdl3::init(flags)) {
	    sdl3::log("Init failed: %s", sdl3::getError());
	    return -1;
	}
	defer sdl3::quit();

    // Create SDL window
    SdlWindowFlags wflags;  // all false by default
    SdlWindow* window = sdl3::createWindow("Chip3 - Chip8 emulator in C3", 605, 415, wflags);
    if (window == null) { return -1; }
    defer sdl3::destroyWindow(window);

    // Create SDL renderer
    video_info.renderer = sdl3::createRenderer(window, null);
    if (video_info.renderer == null)  return -1;
    defer sdl3::destroyRenderer(video_info.renderer);

    // Create SDL Texture
    video_info.texture = sdl3::createTexture(video_info.renderer, sdl3::SdlPixelFormat.XRGB32, SdlTextureAccess.STREAMING, video_info.width, video_info.height);
    if (video_info.texture == null) { return -1; }
    sdl3::setTextureScaleMode(video_info.texture, sdl3::SdlScaleMode.NEAREST);
    defer sdl3::destroyTexture(video_info.texture);

    // SDL Surface
    SdlSurface* surface = null;

    sdl3::showWindow(window);

    // Get the pixel format details to use MapRGB correctly
	sdl3::SdlPixelFormatDetails* details = sdl3::getPixelFormatDetails(sdl3::SdlPixelFormat.XRGB32);

    // Map colors
    pixelInk = sdl3::mapRGB(details, null, 0x0a, 0x0a, 0x0a);
    pixelPaper = sdl3::mapRGB(details, null, 0xc8, 0xc8, 0xc8);

    char* rom = null;
    int rom_len = 0;

    if (args.len > 1) {
   		// This returns an 'anyfault', so we use 'try' or catch it
        // The result is a []char (a slice of characters)
        char[]? data = file::load_temp(args[1]);
        if (catch err = data) {
            io::printfn("File open error: %s", err);
            return -1;
        }
        rom = &data[0];
        rom_len = data.len;
        io::printfn("Loaded ROM: %s of length %d", rom, rom_len);
    } else {
        rom = &chip3::bootRom[0];
        rom_len = chip3::bootRom.len;
    }

    // Boot the chip3 emulator
    chip3::init();
    parseArgs(args);
    chip3::boot(rom, rom_len);

    bool running = true;

    // Main loop
    while (running) {
        SdlEvent e;
        ulong start_ticks = sdl3::getTicks();

        while (sdl3::pollEvent(&e)) {
        	machineState = handleEvent(e);
            if (machineState == MachineState.FINISHED) {
                running = false;
            } else if (machineState == MachineState.INIT) {
	            machineState = MachineState.RUNNING;
	            chip3::boot(rom, rom_len);
            }
        }

        if (machineState != MachineState.PAUSED) chip3::step();

        //sdl3::setRenderDrawColor(video_info.renderer, 30, 30, 30, 255);
        sdl3::renderClear(video_info.renderer);
        renderFrame(&video_info, chip3::display);
        sdl3::renderPresent(video_info.renderer);

        ulong end_ticks = sdl3::getTicks();
        ulong elapsed_ms = end_ticks - start_ticks;

        // Sleep if we are running too fast
        if (elapsed_ms < FRAME_TARGET_MS) sdl3::delay((uint)(FRAME_TARGET_MS - elapsed_ms));

        // ST and DT are decremented at 60Hz
        if (chip3::regs.dt > 0) chip3::regs.dt--;
        if (chip3::regs.st > 0) chip3::regs.st--;
    }
  };

  io::printn("Exited chip3.");
  return 0;
}

fn void renderFrame(VideoInfo* video_info, char* chip_display) {
	int pitch = 0;

	if (sdl3::lockTexture(video_info.texture, null, &video_info.pixels, &pitch)) {

	    // Cast the void pointer to a 32-bit unsigned int pointer
	    uint* pixel_ptr = (uint*)video_info.pixels;

		int pitch_pixels = pitch / 4;

	    // Draw the chip display pixels onto the texture
	    for (int y = 0; y < video_info.height; y++) {
	        for (int x = 0; x < video_info.width; x++) {
				int index = (y * pitch_pixels) + x;
				pixel_ptr[index] = chip_display[y * video_info.width + x] == chip3::PIXEL_OFF ? pixelPaper : pixelInk;
	        }
	    }

	    sdl3::unlockTexture(video_info.texture);
	    sdl3::renderTexture(video_info.renderer, video_info.texture, null, null);
    }
}
