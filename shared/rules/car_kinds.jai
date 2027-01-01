// Fleet table from game/cruiser.lua, game/vehicle.lua, game/rollover.lua,
// game/optics.lua and data/{cruiser,jeep,truck,atv}.lua. Kind 0 is empty.
CAR_CRUISER :: 1; CAR_JEEP :: 2; CAR_TRUCK :: 3; CAR_ATV :: 4;
Car_Kind :: struct {
    radius,half,front,rear,turn,velocity,spring,grip,reverse:float64;
    ratios:[5]float64;
    width,length,roof,reverse_limit,drag,service,boost,camera,power,idle:float64;
    gears:int;
    // Upshift speed, seconds off power, a(v)=max(floor,launch-slope*v).
    curve:[5][5]float64;
    // Intercept, RPM per m/s, seconds holding the outgoing revs.
    rev:[5][3]float64;
    coast:[5][3]float64;    // the third column is a ceiling, zero without a row
    down:[5]float64;        // zero keeps the ordinary kickdown
    rise:float64;
    lock,yaw,accel,rolling,response,brakes,turbo:float64;
    // Off the wheels. Mass centre, spring rates, damping and hull heights.
    mass_y,mass_z,front_rate,rear_rate,ratio,damper,kick,belly,sill,belt,hood,tail,cabin0,cabin1:float64;
    seat_count:int;
    seats:[5][3]float;      // +X left, socket height, +Z forward
    first,chase:[5][4]float; // degrees left, right, up and down
}
// The owner found the ATV too fast, December 27, 2026. January's reached 22 m/s in 3.6 s
// on W and 26.9 with Shift. Launch and turns below these limits stay as measured.
ATV_SPEED :: 21.0; ATV_BOOST :: 24.5; // m/s, 76 and 88 km/h. They were 26.4 and 27.5
CHASE_VIEW :: float.[360,360,15,45];
car_kinds:[5]Car_Kind=.[
    .{},
    .{radius=0.3471294,half=0.78,front=1.575085,rear=-1.291564,turn=25,velocity=100,spring=20,grip=1.35,reverse=30,
      ratios=.[0,27,16,11.5,10],width=0.975,length=2.68,roof=1.55,reverse_limit=6.7,drag=3.18,service=0,boost=29.65,camera=8,power=1,idle=302.7,gears=4,
      mass_y=0.28,mass_z=0.55,front_rate=20,rear_rate=20,ratio=1.5,damper=0.2,kick=0.55,belly=0.22,sill=0.34,belt=0.75,hood=0.95,tail=1,cabin0=-1.1,cabin1=0.45,
      seat_count=5,seats=.[.[0.35,0.5,0.295],.[-0.424,0.44,0.1],.[0.39,0.44,-0.8],.[-0.39,0.44,-0.8],.[0,0.4,-0.8]],
      first=.[.[160,160,10,12.5],.[130,125,12,12.5],.[100,160,8,12.5],.[160,100,8,12.5],.[15,15,1,14]],
      chase=.[CHASE_VIEW,.[110,120,0,20],.[160,85,0,20],.[85,155,0,20],.[85,85,0,20]]},
    .{radius=0.3885403,half=0.8564799,front=1.245206,rear=-1.036497,turn=20,velocity=100,spring=16,grip=1.35,reverse=30,
      ratios=.[0,30,16,13.4,12],width=1,length=2.03,roof=1.81,reverse_limit=6.88,drag=4.4,service=18,boost=25.2,camera=7,power=0.92,idle=315.9,gears=4,
      curve=.[.[0,0,0,0,0],.[6.45,0.36,17,1.45,0.1],.[12,0.14,13.45,0.76,0.1],.[15.8,0.16,14.25,0.72,0.1],.[0,0,20.95,1,0.14]],
      rev=.[.[0,0,0],.[4790,100,0.17],.[3300,173,0],.[3350,123,0],.[2720,135,0]],rise=24700,
      coast=.[.[0,0,0],.[0,0,0],.[0,0,0],.[0,0,0],.[0,240,6000]],
      lock=21,yaw=1.57,accel=19.4,rolling=19.4,response=14,brakes=11,turbo=24.5,
      mass_y=0.45,mass_z=0.28,front_rate=16,rear_rate=16,ratio=1.5,damper=0.2,kick=0.5,belly=0.26,sill=0.52,belt=0.95,hood=1.15,tail=1.7,cabin0=-1.6,cabin1=0.15,
      seat_count=5,seats=.[.[0.4,0.802,-0.258],.[-0.454,0.735,-0.378],.[0.39,0.752,-1.043],.[-0.39,0.752,-1.043],.[0,0.752,-1.043]],
      first=.[.[150,155,0,12.5],.[128,90,15,12.5],.[130,170,1,14],.[170,125,1,14],.[15,15,1,14]],
      chase=.[CHASE_VIEW,.[70,110,0,20],.[170,120,0,20],.[110,170,0,20],.[90,90,0,20]]},
    .{radius=0.3572568,half=0.8564799,front=1.418606,rear=-1.190129,turn=10,velocity=100,spring=16,grip=1.25,reverse=30,
      ratios=.[0,28,15,12.3,0],width=1.07,length=2.24,roof=1.79,reverse_limit=6.26,drag=3.45,service=12.55,boost=22.5,camera=8,power=0.78,idle=267.3,gears=3,
      curve=.[.[0,0,0,0,0],.[6.85,0.53,16.3,1.45,0.1],.[11.85,0.31,16.7,0.98,0.1],.[0,0,21.3,1.32,0.16],.[0,0,0,0,0]],
      rev=.[.[0,0,0],.[4150,110,0.52],.[2540,185,0.27],.[2710,143,0],.[0,0,0]],rise=19500,
      coast=.[.[0,0,0],.[-990,850,2560],.[-210,300,6000],.[-210,300,6000],.[0,0,0]],down=.[0,0,5.95,0,0],
      lock=17,yaw=1.31,accel=16.4,rolling=16.86,response=10,brakes=9.5,turbo=21.5,
      mass_y=0.68,mass_z=0.48,front_rate=16,rear_rate=18,ratio=1.35,damper=0.2,kick=0.55,belly=0.26,sill=0.42,belt=1,hood=1.15,tail=1.1,cabin0=-0.4,cabin1=0.35,
      seat_count=5,seats=.[.[0.4,0.782,0.13],.[-0.454,0.722,0],.[0.4,0.697,-0.7],.[-0.4,0.697,-0.7],.[0.152,0.697,-1.343]],
      first=.[.[160,160,0,12.5],.[150,115,20,13],.[95,95,25,20],.[95,95,25,20],.[95,95,25,20]],
      chase=.[CHASE_VIEW,.[100,140,0,20],.[95,95,15,30],.[95,95,15,30],.[80,80,15,30]]},
    .{radius=0.2715748,half=0.4336129,front=0.5263962,rear=-0.6916556,turn=75,velocity=ATV_SPEED*3.6,spring=16,grip=1.5,reverse=20,
      ratios=.[0,30,15,11,9],width=0.57,length=0.99,roof=1.1,reverse_limit=11.68,drag=2.43,service=10.44,boost=ATV_BOOST,camera=5,power=1.12,idle=349.2,gears=4,
      curve=.[.[0,0,0,0,0],.[6.9,0.09,18.5,1.5,0.1],.[12.1,0.08,14.7,0.68,0.1],.[16.05,0.18,15.3,0.6,0.1],.[0,0,21,0.86,0.2]],
      rev=.[.[0,0,0],.[4520,231,0.015],.[2440,265,0],.[1850,218,0],.[1810,177,0]],rise=28900,
      coast=.[.[0,0,0],.[0,0,0],.[0,0,0],.[1230,183,6000],.[0,245,6000]],down=.[0,0,0,7.25,10.5],
      lock=26,yaw=1.95,accel=22,rolling=22,response=19,brakes=12,turbo=ATV_BOOST,
      mass_y=0.18,mass_z=-0.1,front_rate=16,rear_rate=16,ratio=2.5,damper=0.5,kick=0.1,belly=0.25,sill=0.3,belt=0.5,hood=0.8,tail=0.9,cabin0=0,cabin1=0.3,
      seat_count=2,seats=.[.[0,0.902,-0.318],.[0,0.894,-0.649],.[0,0,0],.[0,0,0],.[0,0,0]],
      first=.[.[110,110,0,15],.[90,90,25,20],.[0,0,0,0],.[0,0,0,0],.[0,0,0,0]],
      chase=.[CHASE_VIEW,.[80,80,15,45],.[0,0,0,0],.[0,0,0,0],.[0,0,0,0]]}
];
// Truck bed and quad pillion sockets point backwards.
car_seat_back :: (kind:int,seat:int)->bool { return (kind==CAR_TRUCK && seat>=3) || (kind==CAR_ATV && seat==2); }
// January SeatInfo.CAN_FIRE.
car_can_fire :: (kind:int,seat:int)->bool { return seat==0 || (seat>=2 && (seat!=5 || kind==CAR_TRUCK)); }

// Vehicle arithmetic runs in double precision, as the source does.
d_min :: (a:float64,b:float64)->float64 { if a<b return a; return b; }
d_max :: (a:float64,b:float64)->float64 { if a>b return a; return b; }
d_abs :: (a:float64)->float64 { if a<0 return -a; return a; }
d_range :: (x:float64,lo:float64,hi:float64)->float64 { return d_min(hi,d_max(lo,x)); }
d_sat :: (x:float64)->float64 { return d_range(x,0,1); }
d_near :: (v:float64,t:float64,d:float64)->float64 { return v+d_range(t-v,-d,d); }
d_sqrt :: (x:float64)->float64 { return sqrt_fn(x); }
d_sin :: (x:float64)->float64 { return sin_fn(x); }
d_cos :: (x:float64)->float64 { return cos_fn(x); }
d_tan :: (x:float64)->float64 { return sin_fn(x)/cos_fn(x); }
d_atan :: (x:float64)->float64 { return atan2_fn(x,1); }
d_asin :: (x:float64)->float64 { return atan2_fn(x,d_sqrt(d_max(0,1-x*x))); }
d_exp :: (x:float64)->float64 { return math_pow(2.718281828459045,x); }
D_PI :: 3.141592653589793;
