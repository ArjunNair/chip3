/*******************************************
 * Chip3 is a chip8 emulator written in C3.
 * 			© Arjun Nair 2026
 *******************************************/

module chip3;
import std::io;
import std::core::mem;
import std::math;
import std::time;

// Some helper functions to do common bit operations in chip8
macro mask_nnn(o) => (o & 0x0fff);
macro mask_n(o) => (o & 0x0f);             ///Masks the lower nibble
macro mask_xh(o) => ((o & 0xf000) >> 12);  ///Masks the top most nibble of high byte
macro mask_xl(o) => ((o & 0x0f00) >> 8);   ///Masks the lower nibble of high byte
macro mask_yh(o) => ((o & 0x00f0) >> 4);   ///Masks the higher nibble of low byte
macro mask_yl(o) => (o & 0x000f);          ///Masks the lower nibble of low byte
macro mask_high(o) => ((o & 0xff00) >> 8); ///Masks the high byte
macro mask_low(o) => (o & 0x00ff);         ///Masks the lower byte

// Registers used by the Chip8 machine
struct Regs {
  ///There are 16 general purpose 8-bit registers, which are used for most operations.
  ///The 16th register - V(F) - is a special 'Flag' register and shouldn't be used
  ///by programs directly as it's value is dependent on some instructions.
  char[16] v;

  //The 16-bit stack pointer is used to point to the top of the Stack space.
  ushort sp;

  // A 16 bit general purpose register used to store memory addresses. Only 12
  // bits are actually used.
  ushort i;

  // The Program Counter is an internal register and can't be used by chip8 programs.
  ushort pc;

  // These 8 bit registers are used as timers. They are auto-decremented @ 60Hz,
  // when they are non-zero. When regs.dt is non-zero, the chip8 produces a 'tone'.
  // NOTE: These registers are to be auto-decremented *external* to the chip8.
  char dt, st;
}

// The chip8 had just 4k of memory.
char[4096] memory;

// The chip8 includes a hexadecimal charset in binary form where
// each character is of size 5x8 bits.
char[80] charset = {
    0xF0, 0x90, 0x90, 0x90, 0xF0, // 0
    0x20, 0x60, 0x20, 0x20, 0x70, // 1
    0xF0, 0x10, 0xF0, 0x80, 0xF0, // 2
    0xF0, 0x10, 0xF0, 0x10, 0xF0, // 3
    0x90, 0x90, 0xF0, 0x10, 0x10, // 4
    0xF0, 0x80, 0xF0, 0x10, 0xF0, // 5
    0xF0, 0x80, 0xF0, 0x90, 0xF0, // 6
    0xF0, 0x10, 0x20, 0x40, 0x40, // 7
    0xF0, 0x90, 0xF0, 0x90, 0xF0, // 8
    0xF0, 0x90, 0xF0, 0x10, 0xF0, // 9
    0xF0, 0x90, 0xF0, 0x90, 0x90, // A
    0xE0, 0x90, 0xE0, 0x90, 0xE0, // B
    0xF0, 0x80, 0x80, 0x80, 0xF0, // C
    0xE0, 0x90, 0x90, 0x90, 0xE0, // D
    0xF0, 0x80, 0xF0, 0x80, 0xF0, // E
    0xF0, 0x80, 0xF0, 0x80, 0x80  // F
  };

// The chip8 has a stack space for 16 16-bit addresses.
ushort[16] stack;

// Helper variables that aren't part of chip8 definition:
const ushort F_IDX = 15; // Index to the 16th V register.
const char PIXEL_OFF = 0;
const char PIXEL_ON = 1;

// Defines the 'top' of ROM space. 0x000 to 0x1FF are reserved by the ROM.
const short ROM_TOP = 512;

const short DISPLAY_WIDTH = 64;
const short DISPLAY_HEIGHT = 32;

// The original Chip8 specs for the 'shift' instruction required the Vx register
// to be the shifted value of Vy, but someone didn't get the memo apparently and
// most implementations tend to use the shifted value of Vx instead.
// This flag allows for the possibility to use the original specs instead.
// TODO: Mention any programs that use this feature.
bool shiftUsingVY = false;

// Another quirk is that some specs call for the I register to be incremented
// for LD [I], Vx instruction. When enabled, this flag emulates the behaviour.
bool incrementIOnLD = false;

// Holds the value of the key currently being pressed.
char keyPressed;

// The display memory of chip8.
char *display;

// The register instance
Regs regs;

//Default boot ROM to use for initial boot.
//Simpy prints the word READY to screen.
char[*] bootRom = {
  0x00, //0x200 CLS
  0xe0,
  0xa2, //0x202 LOAD I, 0x21a - Sprite data address
  0x1a,
  0x64, //0x204 LOAD r4, 5 - 5 bytes per sprite
  0x05,
  0x61, //0x206 LOAD r1, 1 - the sprite counter
  0x01,
  0x62, //0x208 LOAD r2, $12 - X Position
  0x12,
  0x63, //0x20a LOAD r3, $0c - Y position
  0x0c,
  0xd2, //0x20c DRAW r2, r3, $5 - Draw sprite
  0x35,
  0x72, //0x20e ADD r2, 5 - Add 5 to X Position
  0x05,
  0xf4, //0x210 ADD I, r4 - Move I to next sprite
  0x1e,
  0x71, //0x212 ADD r1, 1 - Increment sprite counter
  0x01,
  0x31, //0x214 SE 1, 6 - Skip next instruction if r1 = 6
  0x06,
  0x12, //0x216 JUMP to 0x20c
  0x0c,
  0x12, //0x218 JUMP here - infinite loop
  0x18,

  //Sprite data - starts at 0x21a
  //R
  0xe0,   //11100000
  0x90,   //10010000
  0xe0,   //11100000
  0x90,   //10010000
  0x90,   //10010000
  //E
  0xf0,   //11110000
  0x80,   //10000000
  0xf0,   //11110000
  0x80,   //10000000
  0xf0,   //11110000
  //A
  0xf0,   //11110000
  0x90,   //10010000
  0xf0,   //11110000
  0x90,   //10010000
  0x90,   //10010000
  //D
  0xe0,   //11100000
  0x90,   //10010000
  0x90,   //10010000
  0x90,   //10010000
  0xe0,   //11100000
  //Y
  0x90,   //10010000
  0x90,   //100100000
  0x60,   //01100000
  0x20,   //00100000
  0x20,   //001000000
};


fn void init() {
  io::print("Initializing... ");

  // Copy the charset to first 80 bytes of memory
  mem::copy(&memory, &charset, charset.len);
  // Set the remaining memory to 0
  mem::set(&memory[80], 0, 4016);

  io::printn("done!");
}

fn void boot(char* program, int len) {
  io::print("Booting program... ");
  // Copy the program data to the RAM
  mem::copy(&memory[ROM_TOP], program, len);

  keyPressed = 0xff;
  regs.sp = 0;
  regs.i = 0;
  regs.pc = ROM_TOP;
  regs.dt = 0;
  regs.st = 0;

  mem::set(&stack, 0, stack.len);
  mem::set(&regs.v, 0, regs.v.len);
  random::srand((ulong)time::now().to_seconds());
  display = tmalloc(DISPLAY_WIDTH * DISPLAY_HEIGHT);
  io::printn("done!");
}

fn void clear_display() {
  io::print("Clearing display... ");
  mem::set(display, PIXEL_OFF, DISPLAY_WIDTH * DISPLAY_HEIGHT);
}

ulong opcodeCounter = 0;

fn void step() {
	ushort opcode = (memory[regs.pc] << 8) | memory[regs.pc + 1]; // Big-endian order
	regs.pc += 2;
	// cache common operations
	ushort nnn = (ushort)mask_nnn(opcode);
	char xh = (char)mask_xh(opcode);
	char x = (char)mask_xl(opcode);
	char y = (char)mask_yh(opcode);
	char kk = (char)mask_low(opcode);
	char n = (char)mask_n(opcode);

	switch (xh) {
	  case 0x0:
	    switch (opcode) {
	      case 0x00E0: // CLS
	        clear_display();
	      case 0x00EE: // RET
	        regs.pc = stack[regs.sp];
	        regs.sp--;
	    }
	  case 0x1: // JP addr
	    regs.pc = nnn;
	  case 0x2: // Call addr
	    regs.sp++;
	    stack[regs.sp] = regs.pc;
	    regs.pc = nnn;
	  case 0x3: // SE Vx, byte
	    if (regs.v[x] == kk) regs.pc += 2;
	  case 0x4: // SNE Vx, byte
	    if (regs.v[x] != kk) regs.pc += 2;
	  case 0x5: // SE Vx, Vy
	    if (n != 0) break;
	    if (regs.v[x] == regs.v[y]) regs.pc += 2;
	  case 0x6: // LD Vx, byte
	    regs.v[x] = kk;
	  case 0x7: // ADD Vx, byte
	    regs.v[x] += kk;
	  case 0x8:
	    switch (n)
	    {
	      case 0x0: // LD Vx, Vy
	        regs.v[x] = regs.v[y];
	      case 0x1: // OR Vx, Vy
	        regs.v[x] |= regs.v[y];
	      case 0x2: // AND Vx, Vy
	        regs.v[x] &= regs.v[y];
	      case 0x3: // XOR Vx, Vy
	        regs.v[x] ^= regs.v[y];
	      case 0x4: // ADD Vx, Vy
	        short add = regs.v[x] + regs.v[y];

	        if (add > 255) {
			  regs.v[F_IDX] = 1;
			} else {
			  regs.v[F_IDX] = 0;
			}

	        regs.v[x] = (char)(add & 0xff);
	      case 0x5: // SUB Vx, Vy
	        if (regs.v[y] > regs.v[x]) {
	          regs.v[F_IDX] = 0;
			} else {
	          regs.v[F_IDX] = 1;
			}

	        regs.v[x] = regs.v[x] - regs.v[y];
	      case 0x6: // SHR Vx {, Vy}
	        if (!shiftUsingVY) {
	          regs.v[F_IDX] = regs.v[x] & 0x01;
	          regs.v[x] >>= 1;
	        } else {
	          regs.v[F_IDX] = regs.v[y] & 0x01;
	          regs.v[x] = regs.v[y] >> 1;
	        }
	      case 0x7: // SUBN Vx, Vy
	        if (regs.v[x] > regs.v[y]) {
	          regs.v[F_IDX] = 0;
	        } else {
	          regs.v[F_IDX] = 1;
	        }

	        regs.v[x] = regs.v[y] - regs.v[x];
	      case 0xE: // SHL Vx {,Vy}
	        if (!shiftUsingVY) {
	          regs.v[F_IDX] = ((regs.v[x] & 0x80) >> 7);
	          regs.v[x] <<= 1;
	        } else {
	          regs.v[F_IDX] = ((regs.v[y] & 0x80) >> 7);
	          regs.v[x] = regs.v[y] << 1;
	        }
	    }
	  case 0x9: // SNE Vx, Vy
	    if (n != 0) break;
	    if (regs.v[x] != regs.v[y]) regs.pc += 2;
	  case 0xa: // LD I, addr
	    regs.i = nnn;
	  case 0xb: // JP V0 + addr
	    regs.pc = (ushort)((nnn + regs.v[0]) & 0xfff);
	  case 0xc: // RND Vx, byte
	    char r = (char)random::rand(255);
	    regs.v[x] = (char)(r & kk);
	  case 0xd: // DRW Vx, Vy, nibble
	    regs.v[F_IDX] = 0;
	    for (uint i = 0; i < n; i++) {
	      char sprite = memory[regs.i + i];
	      uint row = (regs.v[y] + i) % DISPLAY_HEIGHT;

	      for (uint f = 0; f < 8; f++) {
	        int b = (sprite & 0x80) >> 7;
	        int col = (regs.v[x] + f) % DISPLAY_WIDTH;
	        int offset = row * DISPLAY_WIDTH + col;

	        if (b == 1) {
				regs.v[F_IDX] |= display[offset];  // collision if pixel was on
				display[offset] ^= 1;              // always flip
	        }

	        sprite <<= 1;
	      }
	    }
	  case 0xe:
	    switch (kk) {
	      case 0x9e: // SKP Vx
	        if (keyPressed == regs.v[x]) regs.pc += 2;
	      case 0xA1: // SKNP Vx
	        if (keyPressed != regs.v[x]) regs.pc += 2;
	    }
	  case 0xf:
	    switch (kk) {
	      case 0x07: // LD Vx, regs.dt
	        regs.v[x] = regs.dt;
	      case 0x0a: // LD Vx, K
	        if (keyPressed != 0xff) {
	          regs.v[x] = keyPressed;
	        } else {
	          regs.pc -= 2;
	        }
	      case 0x15: // LD regs.dt, Vx
	        regs.dt = regs.v[x];
	      case 0x18: // LD regs.dt, Vx
	        regs.st = regs.v[x];
	      case 0x1e: // ADD I, Vx
	        // From Wikipedia:
	        // VF is set to 1 when there is a range overflow (I+VX>0xFFF), and to
	        // 0 when there isn't. This is an undocumented feature of the CHIP - 8
	        // and used by the Spacefight 2091!game
	        if ((regs.i + regs.v[x]) > 0xfff) {
	          regs.v[F_IDX] = 1;
	        } else {
	          regs.v[F_IDX] = 0;
	        }
	        regs.i += regs.v[x];
	        regs.i &= 0xfff;
	      case 0x29: // LD F, Vx
	        regs.i = regs.v[x] * 5;
	        regs.i &= 0xfff;
	      case 0x33: // LD B, Vx
	        char bcd = regs.v[x];
	        char unit = bcd % 10;
	        bcd = bcd / 10;
	        char tens = bcd % 10;
	        bcd = bcd / 10;
	        char hundreds = bcd % 10;
	        memory[regs.i] = hundreds;
	        memory[regs.i + 1] = tens;
	        memory[regs.i + 2] = unit;
	      case 0x55: // LD [I], Vx
	        for (int i = 0; i <= x; i++) memory[regs.i + i] = regs.v[i];
	        if (incrementIOnLD) regs.i += x + 1;
	      case 0x65: // LD Vx, [I]
	        for (int i = 0; i <= x; i++) regs.v[i] = memory[regs.i + i];
	        if (incrementIOnLD) regs.i += x + 1;
	    }
	  }
}
