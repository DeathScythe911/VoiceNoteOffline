"""Convert whisper.cpp turbo.bin + Accento v2 adapter with numpy and libwhisper."""
import ctypes as c, struct, json, math, numpy as np
lib=c.CDLL('./native/libwhisper.so')
quant=lib.quantize_row_q4_1_ref
quant.argtypes=[c.c_void_p,c.c_void_p,c.c_int64]
quant.restype=None
with open('adapter_model.safetensors','rb') as f:
    meta=json.loads(f.read(struct.unpack('<Q',f.read(8))[0]))
    start=f.tell()
weights={}
for name,item in meta.items():
    assert item['dtype']=='F32'
    key=name.removeprefix('base_model.model.model.')
    for a,b in zip('layers self_attn encoder_attn k_proj q_proj v_proj out_proj fc1 fc2'.split(),'blocks attn cross_attn key query value out mlp.0 mlp.2'.split()):
        key=key.replace(a,b)
    weights[key]=np.memmap(f.name,'<f4','r',start+item['data_offsets'][0],tuple(item['shape']))
with open('turbo.bin','rb') as src,open('accento-q4.bin','wb') as out:
    def ints(n):
        return struct.unpack('<'+'i'*n,src.read(4*n))
    header=ints(12)
    assert header[0]==1734831468 and header[-1]==1
    src.seek(math.prod(ints(2))*4,1)
    for i in range(ints(1)[0]):
        src.seek(ints(1)[0],1)
    end=src.tell()
    src.seek(48)
    out.write(struct.pack('<12i',*header[:-1],2003)+src.read(end-48))
    while raw:=src.read(12):
        n,l,t=struct.unpack('<iii',raw)
        assert 0<n<=3 and 0<l<256 and t in (0,1)
        shape=ints(n)
        name=src.read(l).decode()
        size=math.prod(shape)
        data=src.read(size*(4 if t==0 else 2))
        assert len(data)==size*(4 if t==0 else 2)
        if n==2 and name.endswith('.weight') and shape[0]%32==0:
            x=np.frombuffer(data,'<f2' if t else '<f4').astype('f').reshape(shape[::-1])
            key=name[:-7]+'.lora_'
            if key+'A.weight' in weights:
                x+=2*(weights.pop(key+'B.weight')@weights.pop(key+'A.weight'))
            assert np.isfinite(x).all()
            buf=np.empty(size//32*20,'u1')
            quant(x.ctypes.data,buf.ctypes.data,size)
            data=buf.tobytes()
            t=3
        out.write(struct.pack('<iii'+'i'*n,n,l,t,*shape)+name.encode()+data)
assert not weights,list(weights)[:2]
