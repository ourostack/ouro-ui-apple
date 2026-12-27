import ctypes,time,struct,collections,subprocess,sys
lib=ctypes.CDLL("/usr/lib/libproc.dylib")
buf=(ctypes.c_int*20000)();b=ctypes.create_string_buffer(136);t=ctypes.create_string_buffer(96)
def snap():
    r=lib.proc_listallpids(buf,ctypes.sizeof(buf));o={}
    for p in buf[:r]:
        if lib.proc_pidinfo(p,3,ctypes.c_uint64(0),b,136)<=0: continue
        pp=struct.unpack_from("I",b.raw,16)[0];cm=b.raw[48:64].split(b"\0")[0].decode(errors="replace")
        n=0
        if lib.proc_pidinfo(p,4,ctypes.c_uint64(0),t,96)>0: n=struct.unpack_from("i",t.raw,48+4*10)[0]
        o[p]=(pp,cm,n)
    return o
pass
