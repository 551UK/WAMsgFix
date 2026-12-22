"""Validate lazy-binding helper offsets and page hashes; mark the signature plain ad-hoc."""
import struct,sys,hashlib
f=sys.argv[1]; b=bytearray(open(f,'rb').read())
u=lambda i:struct.unpack_from('<I',b,i)[0]; q=lambda i:struct.unpack_from('<Q',b,i)[0]
p=32; sec={}; seg=[]
for _ in range(u(16)):
    c=u(p)
    if c==25:
        seg.append((q(p+24),q(p+40)))
        for j in range(u(p+64)):
            s=p+72+80*j; sec[bytes(b[s:s+16]).split(b'\0')[0].decode()]=(q(s+32),q(s+40),u(s+48),u(s+68))
    elif c==2: sym,strs=u(p+8),u(p+16)
    elif c==11: ind=u(p+56)
    elif c==0x80000022: lb,le=u(p+32),u(p+32)+u(p+36)
    elif c==29: sig=u(p+8)
    p+=u(p+4)
la,lsz,loff,lres=sec['__la_symbol_ptr']; ha,hsz,hoff,_=sec['__stub_helper']
def uleb(i):
    v=s=0
    while 1:
        x=b[i]; i+=1; v|=(x&127)<<s; s+=7
        if x<128: return v,i
n=lsz//8
for k in range(n):
    h=q(loff+8*k)-ha; assert 24<=h<hsz
    i=lb+u(hoff+h+8); assert lb<=i<le
    name=None; target=None
    while True:
        op=b[i]; i+=1; hi,im=op&0xf0,op&15
        if hi==0x70: d,i=uleb(i); target=seg[im][0]+d
        elif hi==0x40: z=b.index(0,i); name=bytes(b[i:z]); i=z+1
        elif hi==0x20: _,i=uleb(i)
        elif hi==0x90: break
        else: assert hi in(0x10,0x30,0x50),hex(op)
    assert target==la+8*k
    s=strs+u(sym+16*u(ind+4*(lres+k))); assert bytes(b[s:b.index(0,s)])==name
print(n,'lazy imports verified')
cd=sig+struct.unpack_from('>I',b,sig+16)[0]
be=lambda o:struct.unpack_from('>I',b,cd+o)[0]
assert be(0)==0xfade0c02
ho,ns,lim,pg=be(16),be(28),be(32),1<<b[cd+39]
for k in range(ns):
    assert hashlib.sha256(b[k*pg:min(lim,(k+1)*pg)]).digest()==bytes(b[cd+ho+32*k:cd+ho+32*k+32])
struct.pack_into('>I',b,cd+12,2)
open(f,'wb').write(b); print(ns,'page hashes verified')
