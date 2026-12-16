shader_type canvas_item;
render_mode unshaded,blend_add;
uniform vec2 rect_size;
uniform float cell=95.0;
uniform int glyph=0;
uniform vec3 neon = vec3(1.0,0.05,0.55);
uniform float focus=0.0;
uniform float phase=0.0;
varying vec2 light_x;
varying vec2 light_y;

void vertex(){
    light_x=normalize(MODEL_MATRIX[0].xy);
    light_y=normalize(MODEL_MATRIX[1].xy);
}

float rounded_box(vec2 p, vec2 half_size, float radius) {
    vec2 q=abs(p)-half_size+radius;
    return length(max(q,vec2(0)))+min(max(q.x,q.y),0.0)-radius;
}
float rect_distance(vec2 p) {return rounded_box(p,vec2(0.488),0.057);}
float line(vec2 p, vec2 a, vec2 b) {
    vec2 v=b-a;
    return length(p-a-v*clamp(dot(p-a,v)/dot(v,v),0.0,1.0));
}
float band(float value,float width,float aa){return 1.0-smoothstep(width-aa,width+aa,abs(value));}
float fall(float d, float width) {float q=d/width; return exp(-q*q);}
vec3 glass(vec2 p,float d,float amount,float aa){
    float outside=max(d,0.0);
    float inside=max(-d,0.0);
    float fill=1.0-smoothstep(-aa,aa,d);
    vec2 light_space=light_x*p.x+light_y*p.y;
    float direction=clamp(0.58-0.32*light_space.x-0.48*light_space.y,0.0,1.0);
    float reflection=pow(max(0.0,1.0-abs(light_space.x*0.45+light_space.y+0.29)),8.0);
    vec3 ink=neon*(0.060+0.145*direction+0.075*reflection+0.095*focus);
    ink+=vec3(0.015,0.019,0.029);
    vec3 light=neon*(0.25*fall(outside,0.075)+0.095*fall(outside,0.165)+0.026*fall(outside,0.34));
    ink+=neon*(0.17*exp(-inside*21.0)+0.036*fall(inside-0.105,0.045));
    vec3 c=mix(light,ink,fill);
    c+=neon*band(d+0.014,0.022,aa)*0.62;
    c+=mix(neon,vec3(1.0),0.80)*band(d+0.008,0.0085,aa)*(0.81+0.16*direction);
    c+=neon*band(d+0.060,0.0045,aa)*(0.40+0.27*direction);
    return c*amount;
}
void fragment(){
    vec2 p=(UV-0.5)*rect_size/cell;
    float aa=clamp(fwidth(p.x)*0.59,0.0015,0.035);
    float d=100.0;
    vec2 local=vec2(0);
    for(int i=0;i<4;i++){
        vec2 c=vec2(0);
        if(glyph==0){
            if(i==0)c=vec2(-1,-0.5); if(i==1)c=vec2(0,-0.5);
            if(i==2)c=vec2(1,-0.5); if(i==3)c=vec2(0,0.5);
        }else if(glyph==1){
            c=vec2(float(i%2)-0.5,float(i/2)-0.5);
        }else{
            if(i==0)c=vec2(0,-0.5);if(i==1)c=vec2(1,-0.5);
            if(i==2)c=vec2(-1,0.5);if(i==3)c=vec2(0,0.5);
        }
        vec2 v=p-c;
        float part=rect_distance(v);
        if(part<d){ d=part; local=v;}
    }
    vec3 lit;
    if(glyph<3){
        lit=glass(local,d,1.0,aa);
        if(glyph==0){
            vec2 offset=vec2(0.026)*sin(phase*6.283185);
            vec2 u=p-offset;
            vec2 dotp=u-vec2(1.04,1.165);
            float pip=rounded_box(dotp,vec2(0.178),0.034);
            lit=max(lit,glass(dotp,pip,0.87,aa));
            float trains=min(line(u,vec2(0.11,1.15),vec2(0.80,1.15)),line(u,vec2(0.33,1.25),vec2(0.73,1.25)));
            trains=min(trains,line(u,vec2(1.01,0.43),vec2(1.01,0.93)));
            trains=min(trains,line(u,vec2(1.10,0.60),vec2(1.10,0.93)));
            float light=0.81*band(trains,0.010,aa)+0.18*fall(trains,0.052);
            lit=max(lit,(neon+vec3(0.11))*light);
        }
    }else{
        float r=length(p);
        float a=atan(p.y,p.x)+0.195;
        float tooth=smoothstep(-0.52,0.57,cos(a*8.0));
        float outer=1.0+0.21*tooth;
        float outline=max(r-outer,0.53-r);
        lit=glass(p,outline,1.0,aa);
        lit+=neon*band(r-0.63,0.007,aa)*0.42;
    }
    COLOR=vec4(lit,1.0);
}
