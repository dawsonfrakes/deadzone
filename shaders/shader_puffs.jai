//
// Smoke, fire, sparks, blood, tracers and marks. card_puffs says what each one is:
//
//     soft 0    a square with a picture that turns to the eye, or hangs from a to b
//     soft 1    a streak of light or of something wet from a to b, without a picture
//     soft 2    a dark mark that lies at a, on something whose upward way is b
//

puff_corner :: (vertex:int,thing:int)->Surface {
    p:=card_puffs[thing]; c:=shape_corner(vertex%6); x:=c.x*2-1; y:=c.y*2-1; s:Surface; at:Vector3;
    s.uv=.{mix(p.from.x,p.to.x,c.x),mix(p.to.y,p.from.y,c.y)}; s.color=p.color; s.size.x=p.soft; s.size.y=p.glow; s.glow=.{x,y,0}; s.open=1; s.rough=1;
    if p.soft>1.5 {
        u:=normalize(cross(p.b,ifx abs(p.b.y)>0.9 then Vector3.{1,0,0} else Vector3.{0,1,0})); v:=cross(p.b,u); cs:=cos(p.turn); sn:=sin(p.turn);
        at=p.a+(u*(x*cs-y*sn)+v*(x*sn+y*cs))*(p.wide*0.5)+p.b*0.012; s.normal=p.b;
    } else {
        long:=p.b-p.a; mid:=(p.a+p.b)*0.5; away:=mid-frame.eye;
        if dot(long,long)>0.000001 { side:=normalize(cross(long,away)); at=mix(p.a,p.b,c.y)+side*(x*p.wide*0.5); }
        else {
            ahead:=normalize(away); right:=normalize(cross(ahead,Vector3.{0,1,0})); up:=cross(right,ahead); cs:=cos(p.turn); sn:=sin(p.turn);
            at=p.a+(right*(x*cs-y*sn)+up*(x*sn+y*cs))*(p.wide*0.5);
        }
        s.normal=.{0,1,0};
        if p.soft<0.5 s.color.w*=clamp((length(away)-0.35)/max(p.wide*0.35,0.4),0,1);      // not into one's face
    }
    s.position=at; s.tangent=.{1,0,0,1}; s.screen=to_screen(at); return s;
} @Vertices

puff :: (s:Surface)->Vector4 {
    c:=s.color; x:=s.glow.x; y:=s.glow.y; day:=0.30+0.70*clamp(normalize(frame.sky.sun).y*1.6,0,1);
    if s.size.x>1.5 { r:=sqrt(x*x+y*y); rough:=0.75+0.25*noise(Vector2.{x*5+s.position.x*3,y*5+s.position.z*3}); c.w*=1-smoothstep(0.35,1,r/rough); return hazy(s,c); }
    if s.size.x>0.5 { c.w*=(1-abs(x))*smoothstep(0,0.3,1-abs(y)); c.xyz=c.xyz*(day+(1-day)*min(s.size.y,1)); if s.size.y>0 c.xyz=c.xyz*(1+s.size.y); return hazy(s,c); }
    p:=sample_color(s.uv); c.xyz=c.xyz*p.xyz; c.w*=p.w; if c.w<0.004 discard();
    if s.size.y>0 { c.xyz=c.xyz*(1+s.size.y); return c; }
    c.xyz=c.xyz*day; return hazy(s,c);
} @Shader
