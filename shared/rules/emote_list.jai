// What one can do for others to see: waving, two dances and sitting. Ticks of the beginning, of the loop, and of the end
Emote_Row :: struct { body:[3]u32; low:u32; name:string; }
EMOTES :: 104;
emote_rows:[EMOTES+1]Emote_Row;
EMOTE_WAVE :: 1; EMOTE_DANCE_1 :: 2; EMOTE_DANCE_2 :: 3;
emotes_open :: () {
    emote_rows[EMOTE_WAVE]=.{.[120,0,0],0,"Wave"};
    emote_rows[EMOTE_DANCE_1]=.{.[0,1200,0],0,"Dance"};
    emote_rows[EMOTE_DANCE_2]=.{.[0,1200,0],0,"Spin"};
    emote_rows[EMOTE_SIT_ID]=.{.[40,36000,0],0,"Sit"};
}
// The height of the eyes while sitting down, thirty times a second
EMOTE_SIT :: float.[1.60,1.59,1.57,1.53,1.48,1.42,1.35,1.28,1.20,1.13,1.06,1.00,0.95,0.91,0.88,0.86,0.85,0.84,0.84];
