//
// The ground, the roads, the lakes, and all that stands there
//

// ---- What stands there

scenery_surface :: (vertex:int,thing:int,cut:float)->Surface {
    c:=card_corners[cast(int)card_order[vertex]];
    t:=card_things[cast(int)card_seen[thing]];
    s1:=sin(t.yaw); c1:=cos(t.yaw);
    p:=Vector3.{c.x*t.wide,c.y*t.high,c.z*t.wide};
    lean:=t.sway*p.y*p.y*0.0009;
    wave:=sin(frame.time*1.3+t.x*0.13+t.z*0.11)+0.5*sin(frame.time*2.9+t.x*0.7+p.x);
    n:=direction(c.normal); a:=direction(c.tangent);
    s:Surface;
    s.position = .{t.x+p.x*c1+p.z*s1+lean*wave,t.y+p.y,t.z-p.x*s1+p.z*c1+lean*wave*0.6};
    s.normal   = .{n.x*c1+n.z*s1,n.y,n.z*c1-n.x*s1};
    s.tangent  = .{a.x*c1+a.z*s1,a.y,a.z*c1-a.x*s1,ifx (c.tangent>>30)!=0 then -1.0 else 1.0};
    s.uv       = .{c.u,c.v};
    s.color    = .{byte_of(c.color,0)*t.tint,byte_of(c.color,1)*t.tint,byte_of(c.color,2)*t.tint,1};
    s.rough    = 1;
    s.metal    = 1;
    s.open     = 1;
    s.cut      = cut;
    s.screen   = to_screen(s.position);
    return s;
}
scenery_corner :: (vertex:int,thing:int)->Surface { return scenery_surface(vertex,thing,0); } @Vertices
scenery_leaf   :: (vertex:int,thing:int)->Surface { return scenery_surface(vertex,thing,0.42); } @Vertices

scenery :: (s:Surface)->Vector4 { t:=textured(s); return lit(t,t.color); } @Shader

// Roads lie a little above the ground, and more so from afar, where depths are less exact.
road_corner :: (vertex:int,thing:int)->Surface {
    s:=scenery_surface(vertex,thing,0); away:=length(s.position-frame.eye);
    s.position.y += min(away*0.0012,0.9); s.screen=to_screen(s.position); return s;
} @Vertices

pane :: (s:Surface)->Vector4 {
    t:=s; t.rough=0.06; t.metal=0; t.normal=normalize(s.normal);
    if dot(t.normal,frame.eye-s.position)<0 t.normal=t.normal*-1.0;
    dirt:=noise(.{s.position.x*3+s.position.z*2,s.position.y*3})*0.12;
    c:=lit(t,.{0.30,0.38,0.40,1}); c.w=0.16+dirt+0.45*pow(1-abs(dot(t.normal,normalize(frame.eye-s.position))),4); return c;
} @Shader

water :: (s:Surface)->Vector4 {
    t:=s; at:=Vector2.{s.position.x,s.position.z}; time:=frame.time; far:=length(s.position-frame.eye); still:=exp(-far*0.004);
    a:=noise(at*0.55+Vector2.{time*0.45,time*0.20})+0.6*noise(at*1.7+Vector2.{-time*0.6,time*0.5});
    b:=noise(at*0.55+Vector2.{7.3-time*0.30,time*0.40})+0.6*noise(at*1.7+Vector2.{time*0.5,3.1+time*0.7});
    t.normal=normalize(Vector3.{(a-0.8)*0.16*still,1,(b-0.8)*0.16*still}); t.rough=0.10; t.metal=0;
    view:=normalize(frame.eye-s.position); flat:=pow(1-abs(view.y),3);
    c:=lit(t,.{0.10,0.24,0.26,1}); c.w=mix(0.72,0.97,flat); return c;
} @Shader

// ---- The ground

ground_high :: (i:int,j:int)->float {
    k:=clamp(j,0,GROUND_CELLS)*GROUND_POINTS+clamp(i,0,GROUND_CELLS);
    v:=card_heights[k>>1]; if k&1 return cast(float)(v>>16)*0.02;
    return cast(float)(v&0xffff)*0.02;
}
ground_kind :: (i:int,j:int)->int {
    k:=clamp(j,0,GROUND_CELLS-1)*GROUND_CELLS+clamp(i,0,GROUND_CELLS-1);
    return cast(int)((card_ground[k>>2]>>(cast(u32)((k&3)*8)))&255);
}
// The same colors that the pictures have from afar
ground_mean :: (kind:int)->Vector3 {
    if kind=={
        case 0; return .{0.700,0.680,0.452};
        case 1; return .{0.530,0.375,0.245};
        case 2; return .{0.550,0.520,0.483};
        case 3; return .{0.791,0.685,0.518};
        case 4; return .{0.317,0.306,0.287};
        case 5; return .{0.621,0.579,0.517};
        case 6; return .{0.466,0.392,0.248};
        case 7; return .{0.727,0.588,0.357};
    }
    return .{0.363,0.310,0.237};
}
// What the sun of many summers left of a color
earth :: (c:Vector3,kind:int)->Vector3 { l:=dot(c,Vector3.{0.35,0.5,0.15}); return mix(c,Vector3.{l,l,l},ifx kind==1 then 0.40 else ifx kind==7 then 0.22 else 0.12); }
ground_tone :: (i:int,j:int)->Vector3 { k:=ground_kind(i,j); return earth(ground_mean(k),k); }
ground_corner :: (vertex:int,thing:int)->Surface {
    p:=card_patches[thing]; side:=GROUND_SIDE+2; square:=vertex/6; c:=shape_corner(vertex%6);
    a:=square%side+cast(int)c.x; b:=square/side+cast(int)c.y;
    // Each square is cut from one east to one south, as the walkers know it: shape_corner cuts the other way.
    if vertex%6==2 { a=square%side; b=square/side+1; }
    if vertex%6==3 { a=square%side+1; b=square/side; }
    // All around hangs a hem, for the gaps between large and small squares.
    hem:=a==0 || b==0 || a==side || b==side;
    step:=cast(int)p.step; i:=cast(int)p.x+clamp(a-1,0,GROUND_SIDE)*step; j:=cast(int)p.z+clamp(b-1,0,GROUND_SIDE)*step;
    s:Surface;
    s.position=.{GROUND_LEFT+4*cast(float)i,ground_high(i,j),GROUND_TOP+4*cast(float)j};
    s.normal=normalize(Vector3.{ground_high(i-step,j)-ground_high(i+step,j),8*p.step,ground_high(i,j-step)-ground_high(i,j+step)});
    if hem s.position.y-=p.step*1.5;
    s.tangent=.{1,0,0,1};
    s.color=.{1,1,1,1}; s.rough=1; s.open=1; s.size.x=p.kind;
    s.screen=to_screen(s.position);
    return s;
} @Vertices

ground_far_color :: (place:Vector3)->Vector3 {
    at:=Vector2.{(place.x-GROUND_LEFT)/4-0.5,(place.z-GROUND_TOP)/4-0.5};
    i:=cast(int)floor(at.x); j:=cast(int)floor(at.y); f:=Vector2.{fract(at.x),fract(at.y)};
    c:=mix(mix(ground_tone(i,j),ground_tone(i+1,j),f.x),mix(ground_tone(i,j+1),ground_tone(i+1,j+1),f.x),f.y);
    wide:=noise(Vector2.{place.x,place.z}*0.021)*0.6+noise(Vector2.{place.x,place.z}*0.09)*0.4;
    return c*mix(0.82,1.08,wide);
}
ground_far :: (s:Surface)->Vector4 { c:Vector4; c.xyz=ground_far_color(s.position); c.w=1; t:=s; t.normal=normalize(s.normal); t.rough=0.96; return lit(t,c); } @Shader

// Near the eye each surface is drawn by itself, with its own pictures, and only where there is more of it than of any other.
ground_near :: (s:Surface)->Vector4 {
    kind:=cast(int)(s.size.x+0.5); flat:=Vector2.{s.position.x,s.position.z};
    bend:=Vector2.{noise(flat*0.9)+0.5*noise(flat*3.1),noise(flat*0.9+Vector2.{31.7,12.9})+0.5*noise(flat*3.1+Vector2.{7.7,45.1})}-Vector2.{0.75,0.75};
    at:=(flat-Vector2.{GROUND_LEFT,GROUND_TOP})/4-Vector2.{0.5,0.5}+bend*0.85;
    i:=cast(int)floor(at.x); j:=cast(int)floor(at.y); x:=fract(at.x); y:=fract(at.y);
    a:=ground_kind(i,j); b:=ground_kind(i+1,j); c:=ground_kind(i,j+1); d:=ground_kind(i+1,j+1);
    wa:=(1-x)*(1-y); wb:=x*(1-y); wc:=(1-x)*y; wd:=x*y;
    mine:=weigh(kind,a,b,c,d,wa,wb,wc,wd);
    if mine<max(max(weigh(a,a,b,c,d,wa,wb,wc,wd),weigh(b,a,b,c,d,wa,wb,wc,wd)),max(weigh(c,a,b,c,d,wa,wb,wc,wd),weigh(d,a,b,c,d,wa,wb,wc,wd)))-0.0001 discard();

    far:=length(s.position-frame.eye); size:=ifx kind==2 then 7.0 else ifx kind==6 then 3.2 else 4.3;
    t:=s; t.uv=flat/size; t.normal=normalize(s.normal); t.cut=0;
    near:=textured(t);
    wide:=sample_color(flat/(size*5.3)+Vector2.{0.37,0.11});         // seen twice, so that nobody finds where it repeats
    mean:=ground_mean(kind); tint:=(wide.x+wide.y+wide.z)/(mean.x+mean.y+mean.z);
    color:=earth(near.color.xyz*mix(1,tint,0.5),kind);
    gone:=smoothstep(120,270,far);
    near.color.xyz=mix(color,ground_far_color(s.position),gone);
    near.normal=normalize(mix(near.normal,t.normal,gone)); near.rough=mix(near.rough,0.96,gone); near.open=mix(near.open,1,gone); near.metal=0;
    return lit(near,near.color);
} @Shader
weigh :: (kind:int,a:int,b:int,c:int,d:int,wa:float,wb:float,wc:float,wd:float)->float {
    w:=0.0; if a==kind w+=wa; if b==kind w+=wb; if c==kind w+=wc; if d==kind w+=wd; return w;
}

// ---- Grass around the eye: a tuft in each square of a grid, unless something else than grass grows there

grass_corner :: (vertex:int,thing:int)->Surface {
    s:Surface; e:=frame.eye;
    gx:=floor(e.x/GRASS_STEP)+cast(float)(thing%GRASS_SIDE-GRASS_SIDE/2); gz:=floor(e.z/GRASS_STEP)+cast(float)(thing/GRASS_SIDE-GRASS_SIDE/2);
    r:=Vector2.{chance(Vector2.{gx,gz}),chance(Vector2.{gz+17.3,gx-4.1})}; x:=(gx+r.x)*GRASS_STEP; z:=(gz+r.y)*GRASS_STEP;
    at:=Vector2.{(x-GROUND_LEFT)/4,(z-GROUND_TOP)/4}; i:=cast(int)floor(at.x); j:=cast(int)floor(at.y); kind:=ground_kind(i,j);
    far:=length(Vector2.{x-e.x,z-e.z}); most:=GRASS_SIDE*GRASS_STEP*0.5; patch:=noise(Vector2.{x,z}*0.16);
    size:=(0.55+0.6*r.y)*(1-smoothstep(most*0.72,most*0.97,far))*smoothstep(0.30,0.55,patch);
    if kind==6 size*=ifx r.x<0.35 then 0.8 else 0; else if kind!=0 size=0;
    // none of it on the edge to another surface
    if ground_kind(i-1,j)!=kind || ground_kind(i+1,j)!=kind || ground_kind(i,j-1)!=kind || ground_kind(i,j+1)!=kind size*=0;
    if size<0.05 { s.screen=.{0,0,-1,1}; return s; }
    c:=card_corners[cast(int)card_order[vertex]]; f:=Vector2.{fract(at.x),fract(at.y)}; a:=ground_high(i+1,j); b:=ground_high(i,j+1);
    y:=ifx f.x+f.y<1 then ground_high(i,j)+(a-ground_high(i,j))*f.x+(b-ground_high(i,j))*f.y else ground_high(i+1,j+1)+(b-ground_high(i+1,j+1))*(1-f.x)+(a-ground_high(i+1,j+1))*(1-f.y);
    turn:=r.x*6.28; s1:=sin(turn); c1:=cos(turn); p:=Vector3.{c.x,c.y,c.z}*size; lean:=p.y*0.16*(sin(frame.time*1.7+x*0.4+z*0.3)+0.5*sin(frame.time*3.7+x));
    s.position=.{x+p.x*c1+p.z*s1+lean,y+p.y-0.02,z-p.x*s1+p.z*c1+lean*0.5};
    s.normal=normalize(Vector3.{(c.x*c1+c.z*s1)*0.25,1,(c.z*c1-c.x*s1)*0.25}); s.uv=.{c.u,c.v};
    tint:=(0.86+0.3*noise(Vector2.{x,z}*0.05))*mix(1.1,0.72,clamp(far/most,0,1)); s.color=.{tint,tint,tint*0.95,1}; s.rough=1; s.open=mix(0.65,1,clamp(c.y*2.2,0,1)); s.cut=0.42;
    s.screen=to_screen(s.position); return s;
} @Vertices

// ---- The sky: a clear afternoon at the end of summer

cloud_at :: (p:Vector2)->float { return noise(p)*0.5+noise(p*2.1+Vector2.{5,1})*0.27+noise(p*4.3+Vector2.{1,9})*0.15+noise(p*8.9)*0.08; }
heaven :: (b:Backdrop)->Vector4 {
    way:=normalize(b.way); c:=haze_color(way); sun:=normalize(frame.sky.sun); near:=max(dot(way,sun),0);
    if way.y>0.01 {
        p:=Vector2.{way.x,way.z}/(way.y+0.12)*1.5+Vector2.{frame.time*0.004,frame.time*0.002};
        thick:=smoothstep(0.50,0.78,cloud_at(p)); under:=cloud_at(p+Vector2.{sun.x,sun.z}*0.12);
        light:=mix(Vector3.{1.0,0.98,0.94},Vector3.{0.66,0.71,0.78},smoothstep(0.45,0.85,under));
        c=mix(c,light,thick*smoothstep(0.01,0.22,way.y)*0.88);
    }
    c+=frame.sky.light*(pow(near,900)*14+pow(near,60)*0.18);
    out:Vector4; out.xyz=c; out.w=1; return out;
} @Background
