import ctypes,pathlib,json
root=pathlib.Path(__file__).resolve().parents[2]
lib=ctypes.CDLL('liblua5.4.so.0')
for name,args,result in [('luaL_newstate',[],ctypes.c_void_p),('luaL_openlibs',[ctypes.c_void_p],None),('luaL_loadstring',[ctypes.c_void_p,ctypes.c_char_p],ctypes.c_int),('lua_pcallk',[ctypes.c_void_p,ctypes.c_int,ctypes.c_int,ctypes.c_int,ctypes.c_longlong,ctypes.c_void_p],ctypes.c_int),('lua_tolstring',[ctypes.c_void_p,ctypes.c_int,ctypes.c_void_p],ctypes.c_char_p),('lua_close',[ctypes.c_void_p],None)]:
 f=getattr(lib,name);f.argtypes=args;f.restype=result
s=lib.luaL_newstate();lib.luaL_openlibs(s)
def run(code):
 if lib.luaL_loadstring(s,code.encode()) or lib.lua_pcallk(s,0,0,0,0,None):raise RuntimeError(lib.lua_tolstring(s,-1,None).decode())
files=list(root.rglob('*.lua'))
for p in files:run('assert(loadfile('+json.dumps(str(p))+'))')
print('PASS syntax',len(files),'Lua files')
run('ADDON_ROOT='+json.dumps(str(root))+'; dofile(ADDON_ROOT.."/tests/Companion/test.lua")')

lib.lua_close(s)
# Every toc entry must resolve, including newly added integration files.
for toc in root.glob('*.toc'):
 for line in toc.read_text().splitlines():
  if line.strip() and not line.startswith('#'):
   assert (root/line.replace('\\','/')).exists(),(toc,line)
print('PASS TOC load paths')
