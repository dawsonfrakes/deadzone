//
// What the server tells
//
// A player has two numbers. `who` is the one of the engine. Their place in the match is another, from 1 to NET_SLOTS, and
// bots have such places too. All rules work with places. The server keeps the truth in the variables of the rules, and after
// each tick it copies what others may know in here: server/tell.jai. The player's own computer copies it back into the
// same variables: client/news.jai.
//

Person :: struct { #as using base:Base_Player; }
players:[NET_SLOTS]Person; @Networked

Wish :: struct { #as using base:Base_Input; move:Net_Move; free:bool; eye_x,eye_y,eye_z:s16; } // where somebody flies about who only watches, in quarters of a metre
inputs:[NET_SLOTS]Wish;

SIGHT :: 900.0;

// Everybody in the match, as others see them
Body :: struct {
    active:bool;
    hidden:bool=true;       // from the engine. We draw them ourselves
    position:Vector3;
    sight:float;
    player:Walker;
    fighter:Fighter;
    round:Round_Player;
}
entities:[NET_SLOTS]Body; @Networked

Told_Door  :: struct { door:Door_State; tick:u32; }
Told_Break :: struct { event:Break_Event; serial:u32; }

Told :: struct {
    tick,serial:u32;                                // of the server, and of the match
    match:Match_State;
    round:Round_State;
    names:[NET_SLOTS][24]u8;
    present:Net_Set;

    drops:[NET_DROPS]Frag_Drop; drop_items,drop_condition:[NET_DROPS]u32;
    loot_items:[32]u32; loot_events:[32]Loot_Event; loot_count:u32;
    explosions:[64]Blast_Event; explosion_count:u32;
    fragments:[64]Frag_State; frag_count:u32;
    sounds:[NET_SOUNDS]Sound_Event; sound_count:u32;
    rounds:[128]Round_Row; round_rows:u32;

    broken:[(PLACEMENT_LIMIT+31)/32]u32;            // and the last of it with how it went
    breaks:[64]Told_Break; break_count:u32;
    door_count:u32;
}
told:Told; @Networked
told_bags:[8192]Bag_Slot; @Networked
told_taken:[2048]u32; @Networked
told_doors:[NET_DOORS]Told_Door; @Networked

// For one player alone
Told_Own :: struct {
    id:u32;                 // whose eyes these are, 0 for nobody's
    watching:bool;          // they are somebody else's
    waiting:bool;           // for the next match
    own:u32;                // one's own place
    player:Walker;
    fighter:Fighter;
    round:Round_Player;
    fleet:Car_Batch;
    cargo:Cargo_State;
}
told_own:[NET_SLOTS]Told_Own; @Networked @Owner
