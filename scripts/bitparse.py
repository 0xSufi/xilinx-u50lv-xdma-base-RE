#!/usr/bin/env python3
"""Minimal UltraScale+ bitstream packet walker: lists register writes and frame-address coverage.
Usage: bitparse.py file.bin|.bit  [--far]"""
import sys, struct, collections
REG = {0:'CRC',1:'FAR',2:'FDRI',3:'FDRO',4:'CMD',5:'CTL0',6:'MASK',7:'STAT',8:'LOUT',9:'COR0',10:'MFWR',11:'CBC',12:'IDCODE',13:'AXSS',14:'COR1',16:'WBSTAR',17:'TIMER',19:'RBCRC_SW',22:'BOOTSTS',24:'CTL1',31:'BSPI'}
CMD = {0:'NULL',1:'WCFG',2:'MFW',3:'DGHIGH/LFRM',4:'RCFG',5:'START',7:'RCRC',8:'AGHIGH',9:'SWITCH',10:'GRESTORE',11:'SHUTDOWN',13:'DESYNC',15:'IPROG',16:'CRCC',17:'LTIMER',18:'BSPI_READ',19:'FALL_EDGE'}
def far_fields(far):
    # US+: block type [26:24], row [23:18], column [17:8], minor [7:0]
    return (far>>24)&7, (far>>18)&0x3f, (far>>8)&0x3ff, far&0xff
def walk(data, verbose=True, max_events=400):
    # find sync
    i = data.find(b'\xaa\x99\x55\x66')
    events=[]; far=None; frames=collections.OrderedDict(); nsync=0
    n=len(data); pos=i
    last_reg=None; wcfg_far=[]
    while pos!=-1 and pos+4<=n:
        w=struct.unpack_from('>I',data,pos)[0]
        if w==0xAA995566:
            nsync+=1; events.append((pos,'SYNC',None)); pos+=4; continue
        typ=w>>29
        if typ==1:
            op=(w>>27)&3; reg=(w>>13)&0x3fff; cnt=w&0x7ff
            last_reg=reg; pos+=4
            if op==2 and cnt:
                vals=struct.unpack_from('>%dI'%cnt,data,pos)
                if reg==1: far=vals[0]; events.append((pos,'FAR',far))
                elif reg==4: events.append((pos,'CMD',CMD.get(vals[0],vals[0])))
                elif reg==2: events.append((pos,'FDRI',(far,cnt)))
                elif reg==10: events.append((pos,'MFWR',(far,cnt)))
                else: events.append((pos,REG.get(reg,reg),vals[0]))
                if reg==4 and vals[0]==13:  # DESYNC: look for the next sync word
                    nx=data.find(b'\xaa\x99\x55\x66',pos+4*cnt)
                    pos = nx if nx!=-1 else n
                    events.append((pos,'RESYNC',None)); continue
            pos+=4*cnt
        elif typ==2:
            op=(w>>27)&3; cnt=w&0x7ffffff; pos+=4
            if last_reg==2: events.append((pos,'FDRI2',(far,cnt)))
            else: events.append((pos,'T2:%s'%REG.get(last_reg,last_reg),cnt))
            pos+=4*cnt
        else:
            pos+=4
    return events,nsync
if __name__=='__main__':
    data=open(sys.argv[1],'rb').read()
    ev,nsync=walk(data)
    print('size',len(data),'sync words',nsync,'events',len(ev))
    c=collections.Counter(e[1] for e in ev); print(dict(c))
    # summarize
    fdri=[e for e in ev if e[1] in('FDRI','FDRI2')]
    print('FDRI writes',len(fdri),'total words',sum(e[2][1] for e in fdri))
    for e in ev[:60]: print(hex(e[0]),e[1], (hex(e[2]) if isinstance(e[2],int) else e[2]))
    print('...')
    for e in ev[-25:]: print(hex(e[0]),e[1], (hex(e[2]) if isinstance(e[2],int) else e[2]))
    if '--far' in sys.argv:
        fars=[e[2] for e in ev if e[1]=='FAR']
        by=collections.Counter((far_fields(f)[0],far_fields(f)[1]) for f in fars)
        print('distinct FAR',len(set(fars)))
        for k in sorted(by): 
            cols=sorted(set(far_fields(f)[2] for f in fars if (far_fields(f)[0],far_fields(f)[1])==k))
            print('blk',k[0],'row',k[1],'nfar',by[k],'cols',cols[0],'..',cols[-1],'ncols',len(cols))
