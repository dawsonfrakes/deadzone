//
// What all of the rules count with.
//

V3   :: [3]float;
Quat :: [4]float;

// The rules count in double precision, and the engine in single. Square roots are made exact again, because walls
// are found with them.
sqrt_fn :: (x:float64)->float64 {
    if x<=0 return 0;
    r:=cast(float64)sqrt(cast(float)x); if r<=0 return 0;
    return 0.5*(r+x/r);
}
sin_fn   :: (x:float64)->float64 { return sin(cast(float)x); }
cos_fn   :: (x:float64)->float64 { return cos(cast(float)x); }
acos_fn  :: (x:float64)->float64 { return acos(cast(float)x); }
atan2_fn :: (y:float64,x:float64)->float64 { return atan2(cast(float)y,cast(float)x); }
math_pow :: (x:float64,y:float64)->float64 { return pow(cast(float)x,cast(float)y); }

// Which square of this size a place is in. Rounds down, also below zero.
grid :: (x:float,size:int)->int {
    a:=x/cast(float)size;
    b:=cast(int)a;
    if cast(float)b>a b-=1;
    return b;
}

// A number out of all there are. Only the server draws them.
chance :: ()->u32 { return cast(u32)random_int(0,0xffffffff); }

puts :: (text:string) { print("%\n",text); }

// Which players, as bits
Net_Set :: struct { bits:[(NET_SLOTS+31)/32]u32; }
set_has :: (s:*Net_Set,i:int)->bool { return ((s.bits[i>>5]>>cast(u32)(i&31))&1)!=0; }
set_add :: (s:*Net_Set,i:int) { s.bits[i>>5]|=cast(u32)1<<cast(u32)(i&31); }
prop_sub :: (a:V3,b:V3)->V3 { return .[a[0]-b[0],a[1]-b[1],a[2]-b[2]]; }
prop_dot :: (a:V3,b:V3)->float { return a[0]*b[0]+a[1]*b[1]+a[2]*b[2]; }
prop_add :: (a:V3,b:V3,t:float)->V3 { return .[a[0]+b[0]*t,a[1]+b[1]*t,a[2]+b[2]*t]; }
frag_unit :: (v:V3)->V3 {
    length:=cast(float)sqrt_fn(prop_dot(v,v));
    if length<0.00001 return .[0,1,0];
    return .[v[0]/length,v[1]/length,v[2]/length];
}
