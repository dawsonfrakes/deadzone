// What a player has on. The server and client share this. Finishes are
// catalog numbers by wardrobe slot (skins.lua), 0 for the starter.
WARD_SLOTS :: 36; // wardrobe slots from 1 to 33, in whole words
MACHETE_SLOT :: 32; MACHETE_PLAIN :: 3; MACHETE_REGARDS :: 5; // its two finishes in the plain weapons of list 28
CHUTE_SLOT :: 33; CHUTE_LIST :: 29; // parachutes. The plain one everyone has comes first
// The catalog list behind a slot.
look_list :: (slot:int)->int { if slot==28 return 4; if slot==MACHETE_SLOT return 28; if slot==CHUTE_SLOT return CHUTE_LIST; if slot>=29 return 16; return slot; }
machete_finish :: (k:int)->bool { return k==MACHETE_PLAIN || k==MACHETE_REGARDS; }
Look :: struct {
    style:[WARD_SLOTS]u16; // there are more than 255 shirts
    worn:u32=cast(u32)1<<31; // gear by its slot, the pair of shoes by theirs
    shredded:u32;            // clothing torn up for cloth
}
LOOK_HELMET :: 1<<4; LOOK_MOTORCYCLE :: 1<<28;
LOOK_NO_HAT :: 255;

