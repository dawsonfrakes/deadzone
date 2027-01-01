// Empty hands and blades from game/melee.lua, in 60 Hz ticks. The view uses
// the source frames of each peak.
Strike :: struct { clip:string; hit,duration:u32; fp,fp_end,body,body_end:float; }
STRIKES :: Strike.[
    .{"jab",12,36,15,60,7,30},.{"cross",24,66,47,90,23,47},.{"lefthook",27,66,30.27,86,14.75,43},
    .{"righthook",24,66,37.27,86,18.83,47},.{"uppercut",21,78,32,94,16,47},
    // Machete, then combat knife.
    .{"bladeslash",24,66,42,90,20,46},.{"bladebackslash",24,66,43,90,20,46},.{"bladechop",24,66,45,90,22,46},
    .{"bladebackchop",24,66,39,90,18,46},.{"bladeslash",24,66,42,90,20,46},.{"bladebackslash",24,66,43,90,20,46},
    .{"bladestab",24,66,28,90,23,46}
];
MELEE_REACH :: 1.5;
melee_set :: (f:*Fighter)->u32,u32 {
    if f.holstered return 1,5;
    n:=gun_number(f.slot);
    if n==GUN_KNIFE return 10,12;
    if n==GUN_MACHETE return 6,9;
    return 0,0;
}
melee_start :: (f:*Fighter) {
    first,last:=melee_set(f);
    if !f.punch f.strike=first;
    else if STRIKES[f.strike-1].duration-f.punch<30 return;
    else { f.strike+=1; if f.strike>last f.strike=first; }
    f.punch=STRIKES[f.strike-1].duration;
}
// True on the contact tick. Changing hands ends a swing.
melee_advance :: (f:*Fighter)->bool {
    if !f.punch return false;
    first,last:=melee_set(f);
    if !first || f.strike<first || f.strike>last { f.punch=0; return false; }
    f.punch-=1;
    s:=*STRIKES[f.strike-1];
    return f.punch==s.duration-s.hit;
}
