// game/deployment.lua. Loose release groups inside the county, shuffled
// independently of connection order.
Round_Spot :: struct { x,z,focus_x,focus_z:float64; }
round_spots:[NET_SLOTS]Round_Spot;
round_roll :: (seed:*int)->float64 {
    seed.*=seed.* * 16807%2147483647;
    return cast(float64)seed.* / 2147483647.0;
}
// With a zone everybody starts inside it: a group reaches 265 m from its middle,
// and a team or the search for a clear floor moves a place up to 160 m more.
ROUND_INSIDE :: 425.0;
// Meters between two places. In a full zone they move closer when no group fits.
ROUND_APART :: 155.0; ROUND_APART_LEAST :: 70.0;
round_apart:float64;
round_plan :: (count:int,seed0:u32,zone:*Round_Zone=null)->bool {
    seed:=cast(int)seed0; if seed<1 seed=1;
    round_roll(*seed); round_roll(*seed);
    placed:=0; round_apart=ROUND_APART;
    while placed<count {
        n:=count-placed; if n>5 n=4;
        first:=placed; good:=false;
        for 1..128 {
            span:float64=3540; if count<=8 || round_roll(*seed)<0.72 span=1780;
            cx:=ROUND_X+(2*round_roll(*seed)-1)*span; cz:=ROUND_Z+(2*round_roll(*seed)-1)*span;
            if zone {
                a:=round_roll(*seed)*ROUND_TAU; r:=(zone.r-ROUND_INSIDE)*sqrt_fn(round_roll(*seed));
                cx=zone.x+r*cos_fn(a); cz=zone.z+r*sin_fn(a);
                if cx-ROUND_X>3540 || cx-ROUND_X< -3540 || cz-ROUND_Z>3540 || cz-ROUND_Z< -3540 continue;
            }
            phase:=round_roll(*seed)*ROUND_TAU;
            for i:1..n {
                a:=phase+(cast(float64)i+round_roll(*seed)*0.24)*ROUND_TAU/cast(float64)n;
                radius:float64; if n>1 radius=155+round_roll(*seed)*110;
                s:Round_Spot=.{cx+radius*cos_fn(a),cz+radius*sin_fn(a),cx,cz};
                clear:=true;
                for k:0..placed-1 {
                    dx:=round_spots[k].x-s.x; dz:=round_spots[k].z-s.z;
                    if dx*dx+dz*dz<round_apart*round_apart { clear=false; break; }
                }
                if !clear break;
                round_spots[placed]=s; placed+=1;
            }
            if placed==first+n { good=true; break; }
            placed=first;
        }
        if !good { if !zone || round_apart*0.9<ROUND_APART_LEAST return false; round_apart*=0.9; }
    }
    for < i:2..count {
        k:=cast(int)(round_roll(*seed)*cast(float64)i);
        s:=round_spots[i-1]; round_spots[i-1]=round_spots[k]; round_spots[k]=s;
    }
    return true;
}
