import SwiftUI
import UIKit

struct CodeSample: Identifiable {
    let id: Int
    let name: String
    let note: String
    let code: String
}

enum CodeSamples {
    static let all: [CodeSample] = [
        CodeSample(id: 0, name: "sinf_view.py", note: "pwn0rz · 解析 SINF（完整）", code: code0),
        CodeSample(id: 1, name: "supf_view.py", note: "pwn0rz · 解析 SUPF（完整）", code: code1),
        CodeSample(id: 2, name: "fairfree.py", note: "FairFree · Frida attach（完整）", code: code2),
        CodeSample(id: 3, name: "fprpc.c", note: "pwn0rz · MIG 502（完整）", code: code3),
        CodeSample(id: 4, name: "krt.h", note: "pwn0rz · 内核运行时符号（完整）", code: code4),
        CodeSample(id: 5, name: "main.c", note: "pwn0rz · uloader（完整）", code: code5),
        CodeSample(id: 6, name: "fpcore.h", note: "本项目 · 模式与结构（完整）", code: code6),
        CodeSample(id: 7, name: "fpcore.c", note: "本项目 · mremap 与判定（完整）", code: code7),
        CodeSample(id: 8, name: "FPBridge.c", note: "本项目 · 树解密与打包（完整）", code: code8),
    ]

    private static let code0 = #"""
#! /usr/bin/env python3
# pwn0rz tools/sinf_view.py
# 作用：解析 SC_Info/*.sinf 的 atom 树，打印 frma / schm / schi / righ / priv / sign。
# 注意：priv 去掉尾部 8 字节再打印；righ 是 4CC + u32 平铺。

from typing import Tuple
import struct

# 读 atom 头：大端 u32 长度 + 4 字节类型
def read_ltv(buff : bytes) -> Tuple[int,str,bytes]:
    assert(len(buff) >= 8)
    (l,t) = struct.unpack('>I4s',buff[0:8])
    assert(l <= len(buff))

    return (l,t.decode(),buff[8:l])

def read_kv(buff : bytes) -> Tuple[str,bytes]:
    assert(len(buff) >= 8)
    (key,) = struct.unpack('>4s',buff[0:4])
    return (key.decode(),buff[4:8]) 

# 逐层拆：sinf → frma/schm/schi/sign；schi → user/iviv/righ/name/priv
def dump_sinf(filename : str):
    # 打开并读取文件
    f = open(filename,'rb')
    buff : bytes = f.read()
    f.close()

    sinf = {}

    pos = 0
    (length,magic,_) = read_ltv(buff[pos:])
    assert(magic == 'sinf')
    pos += 8

    # 遍历 sinf 下的 atom
    while pos < len(buff):
        (length,magic,data) = read_ltv(buff[pos:])
        sinf[magic] = data
        pos += length

    print('sinf.frma:',sinf['frma'].decode())
    
    assert(sinf['schm'] == b'\x00\x00\x00\x00itun\x00\x00\x00\x00')
    print('sinf.schm: itun')

    schi = {}
    schi_data = sinf['schi']
    pos = 0
    # 遍历 schi 下的字段
    while pos < len(schi_data):
        (length,magic,data) = read_ltv(schi_data[pos:])
        schi[magic] = data
        pos += length

    pos = 0
    righ = {}
    # 打印 schi 各项
    for k in schi:
        if k == 'righ':
            # 遍历权利字典
            righ_data = schi['righ']
            while pos < len(righ_data):
                (kname,val)  = read_kv(righ_data[pos:pos+8])
                pos+=8
                righ[kname] = val

            for rk in righ:
                if rk == 'tool':
                    print(f'sinf.schi.righ.{rk}:', righ[rk].decode())
                else:
                    print(f'sinf.schi.righ.{rk}:', '0x' + righ[rk].hex())
        elif k == 'name':
            print('sinf.schi.name:',schi[k].split(b'\x00')[0].decode())
        elif k == 'priv':
            print('sinf.schi.priv:',schi[k][:-8].hex())
        else:
            print(f'sinf.schi.{k}:', '0x' + schi[k].hex())

    # 打印签名
    print('sinf.sign:',sinf['sign'].hex())


if __name__ == '__main__':
    import sys
    if len(sys.argv) <= 1:
        print(f'usage: {sys.argv[0]} /path/to/xxx.sinf')
        sys.exit(1)
    else:
        dump_sinf(sys.argv[1])
"""#

    private static let code1 = #"""
#! /usr/bin/env python3
# pwn0rz tools/supf_view.py
# 作用：解析 .supf / .v5.supf，magic 是 0x03 + "507"，每个架构一段。
# 每段含 sha1、npages、key_data；证书用 OpenSSL 解，RSA 签名 128B 打印 hex。

import struct
from sys import argv
from OpenSSL import crypto
from typing import Tuple

# CPU 类型映射：0x0100000C=arm64，0x0C=armv7/v8
def cpu_type_to_str(cpu_type : int, cpu_subtype: int) -> str:
    if cpu_type == 0x0100000c:
        if cpu_subtype == 0x0 or cpu_subtype == 0x1:
            return 'arm64'
        if cpu_subtype == 0x2:
            return 'arm64e'
    if cpu_type == 0x0000000c:
        if cpu_subtype == 0x6:
            return 'arm_v6'
        if cpu_subtype == 0x9:
            return 'arm_v7'
        if cpu_subtype == 0x13:
            return 'arm_v8'

    return 'unknown'

def read_lv(buff : bytes) -> Tuple[int,bytes]:
    assert(len(buff) >= 8)
    (l,) = struct.unpack('>I',buff[0:4])
    assert(l <= len(buff))

    return (l,buff[4:l+4])

# 先逐段读 KeyPairSegments，再读证书和签名
def dump_supf(filename : str):
    # 打开并读取文件
    f = open(filename,'rb')
    buff : bytes = f.read()
    f.close()
    
    magic = buff[0:4]
    assert(magic == b'\x03507')

    pos = buff[4:]
    (length,segs) = read_lv(pos);
    (nseg,) = struct.unpack('>I',segs[0:4])    

    seg_pos = segs[4:]
    print('KeyPair Segments:')
    for i in range(0,nseg):
        (seg_l,seg_data) = read_lv(seg_pos)
        (cpu_type,cpu_subtype) = struct.unpack('>II',seg_data[0:8])
        sha1_hash = seg_data[8:28]
        (npages,) = struct.unpack('>I',seg_data[28:32])
        print(f'\tSegment {hex(i)}: {cpu_type_to_str(cpu_type,cpu_subtype)}, Keys: {hex(npages)}/4k, sha1sum = {sha1_hash.hex()}')
        seg_pos = seg_pos[seg_l+4:]
    
    print()

    pos = pos[length + 4:]
    (length,seg_data) = read_lv(pos);
    print('Fairplay ',end='')
    cert = crypto.load_certificate(crypto.FILETYPE_ASN1,seg_data)
    subject = cert.get_subject()
    issuer = cert.get_issuer()
    pub_key = cert.get_pubkey()

    dumps = crypto.dump_certificate(crypto.FILETYPE_TEXT,cert)
    print(dumps.decode())


    pos = pos[length + 4:]
    (length,seg_data) = read_lv(pos);
    print('RSA Signature:',seg_data.hex())


if __name__ == '__main__':
    import sys
    if len(sys.argv) <= 1:
        print(f'usage: {sys.argv[0]} /path/to/xxx.supf')
        sys.exit(1)
    else:
        dump_supf(sys.argv[1])
"""#

    private static let code2 = #"""
# FairFree fairfree.py
# 作用：Frida attach 到 fairplayd.H2，加载 fairfree.js。
# 用途：改 SINF 的 mode；明文和 priv 里的加密 mode 必须一起改。

import frida
import sys

jscode = """

"""

with open('fairfree.js') as f:
    jscode = f.read()

def printMessage(message,data):
    if message['type'] == 'send':
        print(' {0}'.format(message['payload']))
    else:
        print(message)

process = frida.get_usb_device().attach('fairplayd.H2')
script = process.create_script(jscode)
script.on('message',printMessage)
script.load()
sys.stdin.read()
"""#

    private static let code3 = #"""
// pwn0rz tools/fprpc.c
// 作用：直接给 fairplayd 发 MIG 502，把 Mach-O 路径用 OOL 传过去，拿回解密数据。
// 关键：msgh_id 502、msgh_size 0x48、cpu_type 0x0100000C、响应两个 OOL。

#include <stdio.h>
#include <stdint.h>
#include <stdlib.h>
#include <mach/mach.h>
#include <CommonCrypto/CommonCrypto.h>
#include <ctype.h>

void hexdump(void *ptr, int buflen) {
  unsigned char *buf = (unsigned char*)ptr;
  int i, j;
  for (i=0; i<buflen; i+=16) {
    printf("%06x: ", i);
    for (j=0; j<16; j++) 
      if (i+j < buflen)
        printf("%02x ", buf[i+j]);
      else
        printf("   ");
    printf(" ");
    for (j=0; j<16; j++) 
      if (i+j < buflen)
        printf("%c", isprint(buf[i+j]) ? buf[i+j] : '.');
    printf("\n");
  }
}


#pragma pack(push, 4)
struct FPRequest{
    mach_msg_header_t header;
    mach_msg_body_t body;
    mach_msg_ool_descriptor_t ool;
    NDR_record_t ndr;
    uint32_t size;
    uint64_t cpu_type;
    uint64_t cpu_subtype;
};

struct FPResponse{
    mach_msg_header_t header;
    mach_msg_body_t body;
    mach_msg_ool_descriptor_t ool1;
    mach_msg_ool_descriptor_t ool2;
    uint64_t unk1;
    uint8_t unk2[136];
    uint8_t unk3[84];
    uint32_t size1;
    uint32_t size2;
    uint64_t unk5;
};
#pragma pack(pop)

// 组 MIG 请求：header + body + OOL 描述符 + NDR + size/cpu_type
int fairplay_rpc(mach_port_t fp_port,const char *filepath,struct FPResponse *res){
    union Message
    {
        struct FPRequest In;
        struct FPResponse Out;
    };
    
    union Message msg;
    bzero(&msg,sizeof(msg));
    struct FPRequest *req = &msg.In;

    // 满足校验器的要求
    req->header.msgh_bits = MACH_MSGH_BITS_COMPLEX | MACH_MSGH_BITS(19, MACH_MSG_TYPE_MAKE_SEND);
    // fairplay MIG 编号 502，定长头 0x48
    req->header.msgh_size = 0x48;
    req->header.msgh_id = 502;
    req->header.msgh_remote_port = fp_port;
    req->header.msgh_local_port = mig_get_reply_port();
    req->header.msgh_voucher_port = MACH_PORT_NULL;
    req->body.msgh_descriptor_count = 1;

    req->size = strlen(filepath) + 1;
    req->ool.size = req->size;

    req->ool.address = strdup(filepath);
    req->ool.type = MACH_MSG_OOL_DESCRIPTOR;
    req->ool.copy = MACH_MSG_PHYSICAL_COPY;
    req->ool.deallocate = FALSE;

    req->ndr = NDR_record;

    req->cpu_type = 0x0100000c;
    req->cpu_subtype = 0x00000000;

    mach_error_t err;
    if( MACH_MSG_SUCCESS != (err =  mach_msg(&req->header,MACH_SEND_MSG | MACH_RCV_MSG | MACH_MSG_OPTION_NONE,req->header.msgh_size,sizeof(struct FPResponse),mig_get_reply_port(),MACH_MSG_TIMEOUT_NONE,MACH_PORT_NULL))){
        printf("[!] failed to send/recv unfreed mig requets : %s\n",mach_error_string(err));
        return -1;
    }

    memcpy(res,&msg.Out,sizeof(struct FPResponse));
    printf("[+] mig requests success\n");
    return 0;
}

// 取 unfreed port，发一次 MIG，打印两个 OOL 和 SHA1
int main(int argc,char *argv[])
{
    if(argc != 2){
        printf("[!] usage : %s : /path/to/executable",argv[0]);
        return 0;
    }

    printf("sizeof(struct FPRequest) = %#lx, sizeof(struct FPResponse) = %#lx\n",sizeof(struct FPRequest),sizeof(struct FPResponse));
    mach_port_t unfreed_port = 0xa03;
    if(KERN_SUCCESS != host_get_unfreed_port(mach_host_self(),&unfreed_port)){
        printf("[!]failed to get unfreed port\n");
        return -1;
    }

    printf("[+] got unfreed port : %#x\n",unfreed_port);

    struct FPResponse res;
    fairplay_rpc(unfreed_port,argv[1],&res);
    
    printf("size : %#x, id : %d, ool vm1 : %p, size = %#x, ool vm2 : %p, size = %#x\n",res.header.msgh_size,res.header.msgh_id,res.ool1.address,res.ool1.size,res.ool2.address,res.ool2.size);

    if(res.header.msgh_size <= 0x24){
        // 响应无效
       printf("[!] mig response invalid\n");
        return -1;
    }
    CC_SHA1_CTX ctx;
    uint8_t hash[20];
    CC_SHA1_Init(&ctx);
    CC_SHA1_Update(&ctx,res.ool1.address,res.ool1.size);
    CC_SHA1_Final(hash,&ctx);

    printf("ool1: \n");
    hexdump(res.ool1.address,res.ool1.size);

    CC_SHA1_Init(&ctx);
    CC_SHA1_Update(&ctx,res.ool2.address,res.ool2.size);
    CC_SHA1_Final(hash,&ctx);

    printf("ool2: \n");
    hexdump(res.ool2.address,res.ool2.size);


    printf("unk1: %#llx\n",res.unk1);

    printf("unk2: \n");
    hexdump(res.unk2,136);
    
    printf("unk3: \n");
    hexdump(res.unk3,84);
    
    printf("size1: %#x\n",res.size1);
    printf("size1: %#x\n",res.size2);


    printf("unk5: %#llx\n",res.unk5);
}
"""#

    private static let code4 = #"""
//
// pwn0rz 创建于 2021/2/5
//

// pwn0rz src/krt.h
// 作用：uloader 需要的内核符号声明（内存 / Mach 端口 / MIG / VM / AES / IOKit）。
// 目的：让 FairPlayIOKit.kext 在用户态跑起来，再用 LLDB 跟。

#ifndef ULOADER_KRT_H
#define ULOADER_KRT_H

#include <mach/mach.h>
#include <stdio.h>
#include <stdlib.h>

struct class_meta {
  const char *class_name;
  void *ctor;
};

extern uint32_t PAGE_SHIFT_CONST;
extern uint32_t kernel_task;
extern uint64_t krt_image_base;

int krt_init(uint64_t image_base);

size_t fp_strlen(const char *str);
void *fp_memcpy(void *dst, const void *src, size_t size);
void *fp_memset(void *b, int c, size_t len);

void fp_read_random(void *buffer, uint32_t size);
int fp_sysctlbyname(const char *name, void *oldp, size_t *oldlenp, void *newp,
                    size_t newlen);
void clock_get_calendar_microtime(uint32_t *secs, uint32_t *microsecs);

void *fp_host_priv_self();
kern_return_t fp_host_get_special_port(void *host_priv, int node, int which,
                                       mach_port_t *port);
void *fp_mig_get_reply_port();
mach_msg_return_t mach_msg_rpc_from_kernel_proper(mach_msg_header_t *msg,
                                                  mach_msg_size_t send_size,
                                                  mach_msg_size_t rcv_size);
void mach_msg_destroy_from_kernel_proper(mach_msg_header_t *msg);
void ipc_port_release_send(void *port);

kern_return_t kmem_alloc(void *map, vm_offset_t *addrp, vm_size_t size,
                         uint32_t tag);
void kmem_free(void *map, vm_offset_t addr, vm_size_t size);
kern_return_t vm_map_copyin(void *src_map, vm_map_address_t src_addr,
                            vm_map_size_t len, boolean_t src_destroy,
                            uint64_t *copy_result);
kern_return_t vm_map_copyout(void *dst_map, vm_map_address_t *dst_addr,void *copy);
void vm_map_copy_discard(void *copy);
kern_return_t vm_map_wire(void* map, vm_map_offset_t start,vm_map_offset_t end,vm_prot_t access_type,boolean_t user_wire);
kern_return_t vm_map_unwire(void *map,vm_map_offset_t start, vm_map_offset_t end,boolean_t user_wire);
kern_return_t fp_vm_deallocate(mach_port_t task,vm_address_t address, vm_size_t size);

int aes_decrypt_key(const unsigned char *key, int key_len, void *ctx);
int aes_decrypt_cbc(const unsigned char *in_blk, const unsigned char *in_iv, unsigned int num_blk,
                    unsigned char *out_blk, void* ctx);
void *IOMalloc(vm_size_t size);
void *IOMallocAligned(vm_size_t size, vm_offset_t alignment);
void IOFree(void *addr, size_t size);
void IOFreeAligned(void *addr, size_t size);

void *IORWLockAlloc();
void IORWLockWrite(void *lock);
void IORWLockRead(void *lock);
void IORWLockUnlock(void *lock);
void IORWLockFree(void *lock);

void *IOLockAlloc(void);
void IOUnlock(void *lock);
void IOLockFree(void *lock);
void IOLockLock(void *lock);

void IOLog(const char *format, ...);

void *OSObject_retain(void *obj);

void *IOService_serviceMatching(const char *class_name, void *table);
void *IOService_waitForService(void *matching, mach_timespec_t *timeout);

#define IOAES_ACC_VTABLE_COUNT 512
// 硬件 AES 加速器，vtable 512 项
struct IOAESAccelerator {
  uint64_t *vtable;
  uint64_t field;
};

struct IOAESAccelerator *IOAESAccelerator_new(const char *class_name);

int IOAESAccelerator_performAES(struct IOAESAccelerator *aesAcc,
                                void *memDescIn, void *memDescOut,
                                unsigned long long size, void *iv,
                                uint32_t operation, void *key_data,
                                unsigned long long unk, unsigned long long unk2,
                                void (*cb)(void *, int), void *arg);

#define IOBUFFMEM_DESC_VTABLE_COUNT 512
// 内核缓冲区描述符
struct IOBufferMemoryDescriptor {
  uint64_t *vtable;
  void *buff;
  size_t capacity;
};

struct IOBufferMemoryDescriptor *IOBufferMemoryDescriptor_inTaskWithOptions(
    uint32_t task, uint32_t options, vm_size_t capacity, vm_offset_t alignment);

struct IOBufferMemoryDescriptor *IOBufferMemoryDescriptor_inTaskWithOptions(
    uint32_t task, uint32_t options, vm_size_t capacity, vm_offset_t alignment);

uint32_t IOBufferMemoryDescriptor_prepare(struct IOBufferMemoryDescriptor *desc,
                                          uint32_t direction);

void *IOBufferMemoryDescriptor_getVirtualAddress(
    struct IOBufferMemoryDescriptor *desc);

#endif // ULOADER_KRT_H
"""#

    private static let code5 = #"""
// pwn0rz src/main.c
// 作用：载入 FairPlayIOKit.kext、注册符号、给未注册符号生成 32B stub、初始化 runtime。
// 入口：macho_load_file 的符号回调；最后调 fairplay_init。

#include "krt.h"
#include "ulinker.h"
#include "tracekit.h"
#include <assert.h>
#include <fcntl.h>
#include <mach/mach.h>
#include <mach/mach_vm.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/mman.h>
#include <sys/stat.h>
#include <unistd.h>
#include <machine/endian.h>
#include <stdbool.h>

struct symbol_register {
  const char *symbol;
  const void *func;
};

#define SYM_REG_COUNT_MAX 4096
uint64_t g_image_slide;

void no_op() {
  void *pc = __builtin_return_address(0);

  fprintf(stderr, "hit no-op function, pc = %p\n",
          (uint8_t *)pc - g_image_slide - 4);
}

// 符号注册表：驱动要调的内核函数，用用户态实现顶替
struct symbol_register sym_regs[SYM_REG_COUNT_MAX] = {

    {"_memcpy", (void *)fp_memcpy},
    {"_memset", (void *)fp_memset},
    {"_read_random", (void *)fp_read_random},
    {"_strlen", (void *)fp_strlen},

    {"_sysctlbyname", (void *)fp_sysctlbyname},
    {"_clock_get_calendar_microtime", (void *)clock_get_calendar_microtime},

    {"_host_priv_self", (void *)fp_host_priv_self},
    {"_host_get_special_port", (void *)fp_host_get_special_port},
    {"_mig_get_reply_port", (void *)fp_mig_get_reply_port},
    {"_mach_msg_rpc_from_kernel_proper",
     (void *)mach_msg_rpc_from_kernel_proper},
    {"_mach_msg_destroy_from_kernel_proper",
     (void *)mach_msg_destroy_from_kernel_proper},
    {"_ipc_port_release_send", (void *)ipc_port_release_send},
    {"_kmem_alloc", (void *)kmem_alloc},
    {"_kmem_free", (void *)kmem_free},
    {"_vm_map_copyin", (void *)vm_map_copyin},
    {"_vm_map_copyout",(void*)vm_map_copyout},
    {"_vm_map_copy_discard",(void*)vm_map_copy_discard},
    {"_vm_map_wire",(void *)vm_map_wire},
    {"_vm_map_unwire",(void*)vm_map_unwire},
    {"_vm_deallocate",(void*)fp_vm_deallocate},

    {"_aes_decrypt_key",(void*)aes_decrypt_key},
    {"_aes_decrypt_cbc",(void*)aes_decrypt_cbc},

    {"_IOMalloc", (void *)IOMalloc},
    {"_IOMallocAligned", (void *)IOMallocAligned},
    {"_IOFree", (void *)IOFree},
    {"_IOFreeAligned", (void *)IOFreeAligned},
    {"_IOLog", (void *)IOLog},

    {"_IORWLockAlloc", (void *)IORWLockAlloc},
    {"_IORWLockWrite", (void *)IORWLockWrite},
    {"_IORWLockRead", (void *)IORWLockRead},
    {"_IORWLockUnlock", (void *)IORWLockUnlock},
    {"_IORWLockFree", (void *)IORWLockFree},

    {"_IOLockAlloc", (void *)IOLockAlloc},
    {"_IOLockLock", (void *)IOLockLock},
    {"_IOLockUnlock", (void *)IOUnlock},
    {"_IOLockFree", (void *)IOLockFree},

    {"__ZN9IOService15serviceMatchingEPKcP12OSDictionary",
     (void *)IOService_serviceMatching},
    {"__ZN9IOService14waitForServiceEP12OSDictionaryP13mach_timespec",
     (void *)IOService_waitForService},
    {"_kernel_task", (void *)&kernel_task},
    {"_PAGE_SHIFT_CONST", (void *)&PAGE_SHIFT_CONST},
    {"__ZN24IOBufferMemoryDescriptor17inTaskWithOptionsEP4taskjmm",
     (void *)IOBufferMemoryDescriptor_inTaskWithOptions},
    {NULL, NULL},
};

void unhandled_imports(uint64_t tagged_id) {
  void *pc = __builtin_return_address(0);

  assert(tagged_id & 0xdeadbeef00000000);

  uint32_t id = tagged_id & UINT32_MAX;
  fprintf(stderr, "unhandled import function %s, pc = %p\n",
          sym_regs[id].symbol, (uint8_t *)pc - g_image_slide);
  uint32_t *branch = (uint32_t *)pc - 1;
  __asm__("BRK #0");
}

const char *kext_path = "files/FairPlayIOKit_macOS_11.2_20D64";

int fairplay_init(struct mach_header_64 *kext){
  // 服务启动相关
  void (*LSKDKext_start)() =
  macho_loaded_resolve_sym(kext, "__Z14LSKDKext_startv");
  int (*cmam7f)() = macho_loaded_resolve_sym(kext, "_cmam7f");

  // ucRunversiond：走硬件 AES
  int (*UeFdbi)(uint32_t task, uint32_t unk1, uint32_t unk2, uint32_t unk3,
                uint8_t * in_sec1, uint8_t * in_sec2, size_t in_size,
                uint8_t * out_sec1, uint8_t * out_se2) =
  macho_loaded_resolve_sym(kext, "_UeFdbi");

  printf(">>> calling LSKDKext_start() @%p...\n",LSKDKext_start);
  LSKDKext_start();

  printf(">>> calling cmam7f()...\n");
  int ret = cmam7f();
  if (ret) {
    fprintf(stderr, "*** cmam7f failed : %d\n", ret);
    return -1;
  }

  return 0;
}

uint32_t fairplay_open(struct mach_header_64 *kext,const char *exec_file){
  uint32_t fp_handle;
  // 打开 fairplay
  int (*fcHfFIGhsx)(const char *path, uint32_t cputype, uint32_t cpusubtype,
                    void *handle) =
  macho_loaded_resolve_sym(kext, "_fcHfFIGhsx");

  printf(">>> calling fairplay open : %p\n", fcHfFIGhsx);
  int ret =
      fcHfFIGhsx(exec_file,
                 CPU_TYPE_ARM64, CPU_SUBTYPE_ARM64_ALL, &fp_handle);

  if (ret) {
    printf("*** fairplay open failed, status %d\n", ret);
    return -1;
  }
  printf(">>> fairplay open success, handle = %#x\n",fp_handle);

  return fp_handle;
}

int fairplay_decrypt_macho64(struct mach_header_64 *kext, uint32_t fp_handle, const struct mach_header_64 *mh_in, struct mach_header_64 *mh_out){
  // 解密一页
  int (*EQlZPp)(uint32_t handle, uint64_t offset, const char *src, char *dst) =
  macho_loaded_resolve_sym(kext, "_EQlZPp");


  struct encryption_info_command_64 *lc_enc_in =
      (struct encryption_info_command_64 *)macho64_get_lc(
          (struct mach_header_64*)mh_in, LC_ENCRYPTION_INFO_64);

  uint32_t cryptoff = macho_swap_endian_32((struct mach_header_64*)mh_in,lc_enc_in->cryptoff);
  uint32_t cryptsize = macho_swap_endian_32((struct mach_header_64*)mh_in,lc_enc_in->cryptsize);
  uint32_t cryptid = macho_swap_endian_32((struct mach_header_64*)mh_in,lc_enc_in->cryptid);
  if(cryptid != 1) {
    printf("not fairplay encrypted executable\n");
    return 0;
  }

  char *encrypted = NULL;
  char *decrypted = malloc(4096);

  for(uint32_t pos =0; pos < cryptsize; pos +=4096){
    encrypted = (char *)mh_in + cryptoff + pos;
    printf(">>> calling fairplay decrypt page : EQlZPp(handle=%#x,off=%#x,src=%p,dst=%p)\n", fp_handle,cryptoff + pos,encrypted,decrypted);
    int ret = EQlZPp(fp_handle, cryptoff + pos, encrypted,decrypted);
    if (ret) {
      printf("*** fairplay decrypt failed, status %d\n", ret);
      return -1;
    }
    memcpy((char *)mh_out + cryptoff + pos, decrypted, 4096);
  }

  struct encryption_info_command_64 *lc_enc_out =
      (struct encryption_info_command_64 *)
          macho64_get_lc(mh_out, LC_ENCRYPTION_INFO_64);
  lc_enc_out->cryptid = macho_swap_endian_32(mh_out,0);
  return 0;
}

int fairplay_decrypt_macho32(struct mach_header_64 *kext, uint32_t fp_handle, const struct mach_header *mh_in, struct mach_header *mh_out){
  // 解密一页
  int (*EQlZPp)(uint32_t handle, uint64_t offset, const char *src, char *dst) =
  macho_loaded_resolve_sym(kext, "_EQlZPp");

  struct encryption_info_command *lc_enc_in =
      (struct encryption_info_command *)macho32_get_lc(
          (struct mach_header*)mh_in, LC_ENCRYPTION_INFO);

  uint32_t cryptoff = macho_swap_endian_32((struct mach_header_64*)mh_in,lc_enc_in->cryptoff);
  uint32_t cryptsize = macho_swap_endian_32((struct mach_header_64*)mh_in,lc_enc_in->cryptsize);
  uint32_t cryptid = macho_swap_endian_32((struct mach_header_64*)mh_in,lc_enc_in->cryptid);
  if(cryptid != 1) {
    printf("not fairplay encrypted executable\n");
    return 0;
  }

  char *encrypted = NULL;
  char *decrypted = malloc(4096);

  for(uint32_t pos =0; pos < cryptsize; pos +=4096){
    encrypted = (char *)mh_in + cryptoff + pos;
    printf(">>> calling fairplay decrypt page : %p\n", EQlZPp);
    int ret = EQlZPp(fp_handle, cryptoff,encrypted,decrypted);
    if (ret) {
      printf("*** fairplay decrypt failed, status %d\n", ret);
      return -1;
    }
    memcpy((char *)mh_out + cryptoff + pos, decrypted, 4096);
  }

  struct encryption_info_command *lc_enc_out =
      (struct encryption_info_command *)
          macho64_get_lc((struct mach_header_64*)mh_out, LC_ENCRYPTION_INFO_64);
  lc_enc_out->cryptid = macho_swap_endian_32((struct mach_header_64*)mh_out,0);
  return 0;
}

int fairplay_decrypt(struct mach_header_64 *kext, const char *filename_in,const char  *filename_out){

  uint32_t handle = fairplay_open(kext,filename_in);
  if(handle == -1){
    return -1;
  }

  // 把 Mach-O 映射进内存
  int fd_in = open(filename_in, O_RDONLY);
  if (fd_in < 0) {
    perror("open macho");
    return -1;
  }

  struct stat st = {0};
  int ret = fstat(fd_in, &st);
  if (ret) {
    perror("fstat macho");
    return -1;
  }

  struct mach_header_64 *mh_in = (struct mach_header_64 *)mmap(
      NULL, st.st_size, PROT_READ, MAP_FILE | MAP_PRIVATE, fd_in, 0);

  if (mh_in == MAP_FAILED) {
    perror("mmap macho");
    return -1;
  }

  // 创建输出文件
  int fd_out = open(filename_out,O_RDWR | O_CREAT | O_TRUNC, (mode_t)0777);
  if(fd_out < 0){
    perror("create decrypted file");
    return -1;
  }

  assert(ftruncate(fd_out,st.st_size) == 0);
  struct mach_header_64 *mh_out = (struct mach_header_64 *)mmap(
      NULL,st.st_size, PROT_READ | PROT_WRITE, MAP_FILE | MAP_SHARED, fd_out, 0);
  if (mh_out == MAP_FAILED) {
    perror("mmap decrypted macho");
    return -1;
  }
  memcpy((void*)mh_out,(void*)mh_in,st.st_size);

  macho_fat_for_each_macho(mh_in,^int(struct mach_header_64 *macho,uint64_t size){
    printf("[*] decrypting macho image[%s] at %p\n",macho_arch_string(macho),macho);
    size_t offset = (uint8_t*)macho - (uint8_t*)mh_in;
    struct mach_header_64 *macho_dec = (struct mach_header_64*)((uint8_t*)mh_out + offset);
    if(macho_is_macho32(macho)){
    }else if(macho_is_macho64(macho)){
      fairplay_decrypt_macho64(kext,handle, (const struct mach_header_64 *)macho,
                                 (struct mach_header_64 *)macho_dec);
    }
    return 0;
  });

  assert(msync(mh_out,st.st_size, MS_SYNC) == 0);
  munmap(mh_out,st.st_size);
  munmap(mh_in,st.st_size);
  close(fd_in);
  close(fd_out);
  return 0;
}

int main(int argc, char** argv)
{
  if (argc != 3) {
    char *cmdname = strrchr(argv[0], '/');
    cmdname = (cmdname) ? cmdname+1 : argv[0];
    printf("Usage: %s <encrypted_binary> <output_path>\n", cmdname);
    return 1;
  }

  // 分配 stub 空间
  mach_vm_address_t stub_code_start;
  mach_vm_size_t stub_code_size = mach_vm_round_page(SYM_REG_COUNT_MAX * 32);
  kern_return_t kr = mach_vm_allocate(mach_task_self(), &stub_code_start,
                                      stub_code_size, VM_FLAGS_ANYWHERE);
  assert(kr == KERN_SUCCESS);

  printf("stub_code start at %#llx\n", stub_code_start);

  struct mach_header_64 *kext = macho_load_file(
      kext_path,
      &g_image_slide, ^const void *(const char *sym, const uint64_t *addr) {
        // 已注册符号：直接返回用户态实现
        uint32_t i = 0;
        for (; i < SYM_REG_COUNT_MAX; i++) {
          if (!sym_regs[i].symbol) {
            break;
          }
          if (strcmp(sym_regs[i].symbol, sym) == 0) {
            return (void *)sym_regs[i].func;
          }
        }

        // 未注册：生成一个 32B stub 跳板
        assert(i + 1 < (SYM_REG_COUNT_MAX - 1));
        sym_regs[i].symbol = sym;
        uint8_t stub_code[32] =
            "\x80\x00\x00\x58" // LDR X0, #16
            "\xa8\x00\x00\x58" // LDR X8, #20
            //"\x00\x00\x20\xd4" //BRK #0
            "\x00\x01\x1f\xd6" // BR X8
            "\x1f\x20\x03\xd5" // NOP
            "SYM_REG_"         // qword : 0xdeadbeef00000000 | sym_reg_id
            "HAN_DLR_";        // qword : handle function

        uint64_t *stub_datas = (uint64_t *)((uint8_t *)stub_code + 16);
        stub_datas[0] = 0xdeadbeef00000000 | i;
        stub_datas[1] = (uint64_t)unhandled_imports;

        // 拷贝 stub 机器码
        memcpy((void *)(stub_code_start + i * 32), (void *)stub_code, 32);
        sym_regs[i].func = (const void *)(stub_code_start + i * 32);

        sym_regs[i + 1].symbol = NULL;
        sym_regs[i + 1].func = NULL;

        return sym_regs[i].func;
      });

  macho_loaded_add_to_all_images(kext,kext_path);

  kr = mach_vm_protect(mach_task_self(), stub_code_start, stub_code_size, false,
                       VM_PROT_READ | VM_PROT_EXECUTE);
  assert(kr == KERN_SUCCESS);

  krt_init((uint64_t)kext);

  // 取 kext 的 __TEXT_EXEC.__text
  struct section_64 *sec_text = macho64_get_sec(kext, "__TEXT_EXEC" , "__text");
  assert(sec_text != NULL);

  // 分配 trace 缓冲并给 text 段插桩
  struct trace_item *buff = malloc(sizeof(struct trace_item) * 1000000);
  set_trace_buff(buff, 1000000);

  uintptr_t sec_text_start = (uintptr_t)kext + sec_text->addr;
  assert( 0 == instrument_area((void*)sec_text_start, sec_text->size));

  printf("[*] press any key to start fairplay\n");

  int ret = fairplay_init(kext);
  if(ret){
    return -1;
  }

  // 示例：4096 字节加密 Mach-O
  // 示例：FAT 格式 Mach-O
  // 示例：iOS 单架构 Mach-O
  ret = fairplay_decrypt(kext, argv[1], argv[2]);


  return ret;
}
"""#

    private static let code6 = #"""
// 本项目 fpcore.h
// 三种调用模式（R/cid2、RX/cid1、R/cid1）、切片信息、单次尝试结果。

#pragma once
#include <stdint.h>
#include <stddef.h>
#include <stdbool.h>

#define FP_MAX_SLICES 8

typedef void (*fp_log_t)(void *ctx, const char *msg);

enum {
    FP_MODE_R_CID2  = 1,
    FP_MODE_RX_CID1 = 2,
    FP_MODE_R_CID1  = 3,
};

typedef struct {
    uint64_t slice_off, slice_size;
    uint32_t cputype, cpusubtype;
    uint32_t filetype;
    uint64_t enc_lc_off;
    uint32_t cryptoff, cryptsize, cryptid;
    uint32_t cs_off, cs_size;
    bool     has_enc;
} fp_slice_t;

typedef struct {
    int      mode;
    bool     addsigs;
    int      sig_errno;
    int      mmap_errno;
    int      mremap_ret, mremap_errno;
    uint64_t pages_total, pages_ok;
    int      first_fail_kr;
    uint64_t first_fail_off;
    bool     changed;
    uint32_t ret_before, ret_after;
    double   ent_before, ent_after;
    double   ms;
} fp_attempt_t;

const char *fp_mode_name(int mode);
int  fp_parse(const char *path, fp_slice_t *slices, int max, int *count, char *err, size_t errlen);
int  fp_attempt(const char *path, const fp_slice_t *s, int mode, bool addsigs, uint8_t *out, fp_attempt_t *res);
void fp_attempt_describe(const fp_attempt_t *a, char *buf, size_t len);
int  fp_probe_file(const char *path, const int *modes, int nmodes, fp_log_t log, void *ctx);
int  fp_decrypt_file(const char *in_path, const char *out_path, fp_log_t log,
                     bool (*should_cancel)(void *), void *ctx);
bool fp_is_macho(const char *path);
"""#

    private static let code7 = #"""
#include "fpcore.h"

#include <dlfcn.h>
#include <errno.h>
#include <fcntl.h>
#include <math.h>
#include <stdarg.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/mman.h>
#include <sys/clonefile.h>
#include <sys/stat.h>
#include <time.h>
#include <unistd.h>
#include <libkern/OSByteOrder.h>
#include <mach/mach.h>
#include <mach/machine.h>
#include <mach-o/fat.h>
#include <mach-o/loader.h>
#include <TargetConditionals.h>

#pragma mark - mremap_encrypted

// 本项目 fpcore.c
// 作用：裸 syscall（x16 = 489）+ 边界检查 + mmap + 逐页读回 + 熵/代码字判定 + 写回。

typedef int (*mremap_encrypted_fn)(void *, size_t, uint32_t, uint32_t, uint32_t);

// 裸 syscall：x16=489 SYS_mremap_encrypted，失败时 errno 取 x0
static int raw_mremap_encrypted(void *addr, size_t len, uint32_t cryptid, uint32_t cputype, uint32_t cpusubtype) {
#if defined(__arm64__) && TARGET_OS_IPHONE
    register uint64_t x0 __asm__("x0") = (uint64_t)addr;
    register uint64_t x1 __asm__("x1") = (uint64_t)len;
    register uint64_t x2 __asm__("x2") = cryptid;
    register uint64_t x3 __asm__("x3") = cputype;
    register uint64_t x4 __asm__("x4") = cpusubtype;
    register uint64_t x16 __asm__("x16") = 489;
    uint64_t failed;
    __asm__ volatile("svc #0x80\n\tcset %[f], cs\n"
                     : "+r"(x0), "+r"(x1), [f] "=r"(failed)
                     : "r"(x2), "r"(x3), "r"(x4), "r"(x16)
                     : "memory", "cc");
    if (failed) { errno = (int)x0; return -1; }
    return (int)x0;
#else
    errno = ENOTSUP;
    return -1;
#endif
}

static int do_mremap_encrypted(void *addr, size_t len, uint32_t cryptid, uint32_t cputype, uint32_t cpusubtype) {
    static mremap_encrypted_fn fn;
    static int resolved;
    if (!resolved) { fn = (mremap_encrypted_fn)dlsym(RTLD_DEFAULT, "mremap_encrypted"); resolved = 1; }
    if (fn) return fn(addr, len, cryptid, cputype, cpusubtype);
    return raw_mremap_encrypted(addr, len, cryptid, cputype, cpusubtype);
}

#pragma mark - helpers

static void logf_(fp_log_t log, void *ctx, const char *fmt, ...) __attribute__((format(printf, 3, 4)));
static void logf_(fp_log_t log, void *ctx, const char *fmt, ...) {
    char buf[2048];
    va_list ap; va_start(ap, fmt); vsnprintf(buf, sizeof buf, fmt, ap); va_end(ap);
    if (log) log(ctx, buf); else fprintf(stderr, "%s\n", buf);
}

static double now_ms(void) {
    struct timespec ts; clock_gettime(CLOCK_MONOTONIC, &ts);
    return ts.tv_sec * 1000.0 + ts.tv_nsec / 1e6;
}

static double entropy(const uint8_t *p, size_t n) {
    if (!n) return 0;
    uint64_t h[256] = {0};
    for (size_t i = 0; i < n; i++) h[p[i]]++;
    double e = 0;
    for (int i = 0; i < 256; i++) if (h[i]) { double q = (double)h[i] / n; e -= q * log2(q); }
    return e;
}

static double entropy_from(const uint64_t *h, size_t n) {
    if (!n) return 0;
    double e = 0;
    for (int i = 0; i < 256; i++) if (h[i]) { double q = (double)h[i] / n; e -= q * log2(q); }
    return e;
}

static uint32_t code_words(const uint8_t *p, size_t n) {
    uint32_t c = 0;
    for (size_t i = 0; i + 4 <= n; i += 4) {
        uint32_t w; memcpy(&w, p + i, 4);
        if (w == 0xd65f03c0 || w == 0xd503237f || w == 0xd65f0fff) c++;
    }
    return c;
}

// 一次遍历同时算：代码字数量、香农熵、字节是否变化
static void analyze_pair(const uint8_t *orig, const uint8_t *dec, size_t n,
                         uint32_t *ret_orig, uint32_t *ret_dec,
                         double *ent_orig, double *ent_dec, bool *changed) {
    uint64_t ha[256] = {0};
    uint64_t hb[256] = {0};
    uint32_t wa = 0, wb = 0;
    bool diff = false;
    size_t i = 0;
    for (; i + 4 <= n; i += 4) {
        uint32_t x, y;
        memcpy(&x, orig + i, 4);
        memcpy(&y, dec + i, 4);
        if (x != y) diff = true;
        if (x == 0xd65f03c0 || x == 0xd503237f || x == 0xd65f0fff) wa++;
        if (y == 0xd65f03c0 || y == 0xd503237f || y == 0xd65f0fff) wb++;
        ha[orig[i]]++; ha[orig[i + 1]]++; ha[orig[i + 2]]++; ha[orig[i + 3]]++;
        hb[dec[i]]++; hb[dec[i + 1]]++; hb[dec[i + 2]]++; hb[dec[i + 3]]++;
    }
    for (; i < n; i++) {
        if (orig[i] != dec[i]) diff = true;
        ha[orig[i]]++;
        hb[dec[i]]++;
    }
    *ret_orig = wa; *ret_dec = wb;
    *ent_orig = entropy_from(ha, n); *ent_dec = entropy_from(hb, n);
    *changed = diff;
}

static bool pread_full(int fd, void *buf, size_t n, off_t off) {
    uint8_t *p = buf;
    while (n) {
        ssize_t r = pread(fd, p, n, off);
        if (r <= 0) { if (r < 0 && errno == EINTR) continue; return false; }
        p += r; n -= r; off += r;
    }
    return true;
}

static bool pwrite_full(int fd, const void *buf, size_t n, off_t off) {
    const uint8_t *p = buf;
    while (n) {
        ssize_t r = pwrite(fd, p, n, off);
        if (r <= 0) { if (r < 0 && errno == EINTR) continue; return false; }
        p += r; n -= r; off += r;
    }
    return true;
}

const char *fp_mode_name(int mode) {
    switch (mode) {
        case FP_MODE_R_CID2:  return "R/cryptid2";
        case FP_MODE_RX_CID1: return "RX/cryptid1";
        case FP_MODE_R_CID1:  return "R/cryptid1";
    }
    return "?";
}

bool fp_is_macho(const char *path) {
    int fd = open(path, O_RDONLY);
    if (fd < 0) return false;
    uint32_t m = 0;
    bool ok = pread(fd, &m, 4, 0) == 4;
    close(fd);
    if (!ok) return false;
    return m == MH_MAGIC_64 || m == MH_MAGIC || m == FAT_CIGAM || m == FAT_CIGAM_64;
}

#pragma mark - parsing

static int parse_thin(int fd, uint64_t off, uint64_t size, fp_slice_t *s, char *err, size_t errlen) {
    struct mach_header_64 mh;
    if (!pread_full(fd, &mh, sizeof mh, off)) { snprintf(err, errlen, "short read (header)"); return -1; }
    if (mh.magic != MH_MAGIC_64) { snprintf(err, errlen, "unsupported magic 0x%x", mh.magic); return -1; }
    memset(s, 0, sizeof *s);
    s->slice_off = off; s->slice_size = size;
    s->cputype = mh.cputype; s->cpusubtype = mh.cpusubtype; s->filetype = mh.filetype;
    if (mh.sizeofcmds > 16 * 1024 * 1024) { snprintf(err, errlen, "sizeofcmds too large"); return -1; }
    uint8_t *cmds = malloc(mh.sizeofcmds);
    if (!cmds || !pread_full(fd, cmds, mh.sizeofcmds, off + sizeof mh)) { free(cmds); snprintf(err, errlen, "short read (cmds)"); return -1; }
    uint32_t pos = 0;
    for (uint32_t i = 0; i < mh.ncmds && pos + 8 <= mh.sizeofcmds; i++) {
        struct load_command *lc = (struct load_command *)(cmds + pos);
        if (lc->cmdsize < 8 || pos + lc->cmdsize > mh.sizeofcmds) break;
        if (lc->cmd == LC_ENCRYPTION_INFO_64 || lc->cmd == LC_ENCRYPTION_INFO) {
            struct encryption_info_command *e = (void *)lc;
            s->has_enc = true;
            s->enc_lc_off = off + sizeof mh + pos;
            s->cryptoff = e->cryptoff; s->cryptsize = e->cryptsize; s->cryptid = e->cryptid;
        } else if (lc->cmd == LC_CODE_SIGNATURE) {
            struct linkedit_data_command *l = (void *)lc;
            s->cs_off = l->dataoff; s->cs_size = l->datasize;
        }
        pos += lc->cmdsize;
    }
    free(cmds);

    if (s->has_enc && s->cryptsize) {
        if ((uint64_t)s->cryptoff + s->cryptsize > s->slice_size) {
            snprintf(err, errlen, "crypt range 0x%x+0x%x exceeds slice 0x%llx",
                     s->cryptoff, s->cryptsize, (unsigned long long)s->slice_size);
            return -1;
        }
    }
    return 0;
}

int fp_parse(const char *path, fp_slice_t *slices, int max, int *count, char *err, size_t errlen) {
    *count = 0;
    int fd = open(path, O_RDONLY);
    if (fd < 0) { snprintf(err, errlen, "open: %s", strerror(errno)); return -1; }
    struct stat st; fstat(fd, &st);
    uint32_t magic = 0;
    if (!pread_full(fd, &magic, 4, 0)) { close(fd); snprintf(err, errlen, "short read"); return -1; }
    int rc = 0;
    if (magic == FAT_CIGAM || magic == FAT_CIGAM_64) {
        bool is64 = magic == FAT_CIGAM_64;
        struct fat_header fh;
        if (!pread_full(fd, &fh, sizeof fh, 0)) { close(fd); snprintf(err, errlen, "short read"); return -1; }
        uint32_t n = OSSwapBigToHostInt32(fh.nfat_arch);
        uint64_t p = sizeof fh;
        for (uint32_t i = 0; i < n && *count < max; i++) {
            uint64_t o, sz; uint32_t ct;
            if (is64) {
                struct fat_arch_64 fa; if (!pread_full(fd, &fa, sizeof fa, p)) break; p += sizeof fa;
                o = OSSwapBigToHostInt64(fa.offset); sz = OSSwapBigToHostInt64(fa.size); ct = OSSwapBigToHostInt32(fa.cputype);
            } else {
                struct fat_arch fa; if (!pread_full(fd, &fa, sizeof fa, p)) break; p += sizeof fa;
                o = OSSwapBigToHostInt32(fa.offset); sz = OSSwapBigToHostInt32(fa.size); ct = OSSwapBigToHostInt32(fa.cputype);
            }
            if (ct != CPU_TYPE_ARM64) continue;
            if (o + sz > (uint64_t)st.st_size) {
                snprintf(err, errlen, "slice %u exceeds file", i);
                rc = -1;
                break;
            }
            char e2[128];
            if (parse_thin(fd, o, sz, &slices[*count], e2, sizeof e2) == 0) {
                (*count)++;
            } else {
                snprintf(err, errlen, "slice %u: %s", i, e2);
                rc = -1;
                break;
            }
        }
    } else if (magic == MH_MAGIC_64) {
        fp_slice_t parsed;
        rc = parse_thin(fd, 0, (uint64_t)st.st_size, &parsed, err, errlen);
        if (rc == 0) {
            if (parsed.cputype == CPU_TYPE_ARM64) {
                slices[0] = parsed;
                *count = 1;
            } else {
                rc = 0;
            }
        }
    } else if (magic == MH_MAGIC) {
        rc = 0;
    } else {
        snprintf(err, errlen, "not a 64-bit Mach-O (magic 0x%08x)", magic);
        rc = -1;
    }
    close(fd);
    return rc;
}

#pragma mark - attempt

// 页对齐检查 → mmap → mremap → vm_read_overwrite 逐页读回
int fp_attempt(const char *path, const fp_slice_t *s, int mode, bool addsigs, uint8_t *out, fp_attempt_t *res) {
    memset(res, 0, sizeof *res);
    res->mode = mode; res->addsigs = addsigs; res->mremap_ret = -1;
    double t0 = now_ms();
    const uint64_t pg = (uint64_t)getpagesize();
    if (!s->has_enc || s->cryptsize == 0) return -1;
    if ((uint64_t)s->cryptoff + s->cryptsize > s->slice_size) { res->mmap_errno = EINVAL; return -1; }
    if (s->slice_off % pg) { res->mmap_errno = EINVAL; return -1; }
    if (s->cryptoff % pg) { res->mremap_errno = EINVAL; return -1; }

    int fd = open(path, O_RDONLY);
    if (fd < 0) { res->mmap_errno = errno; return -1; }

    if (addsigs && s->cs_size) {
        size_t sig_len = (size_t)s->cs_size;
        void *sig = mmap(NULL, sig_len, PROT_READ, MAP_PRIVATE, fd, (off_t)(s->slice_off + s->cs_off));
        if (sig != MAP_FAILED) {
            fsignatures_t fs = { .fs_file_start = (off_t)s->slice_off, .fs_blob_start = sig, .fs_blob_size = s->cs_size };
            if (fcntl(fd, F_ADDFILESIGS_RETURN, &fs) == -1) res->sig_errno = errno;
            munmap(sig, sig_len);
        } else {
            res->sig_errno = errno;
        }
    }

    uint64_t map_len = ((uint64_t)s->cryptoff + s->cryptsize + pg - 1) & ~(pg - 1);
    int prot = PROT_READ | (mode == FP_MODE_RX_CID1 ? PROT_EXEC : 0);
    uint8_t *base = mmap(NULL, map_len, prot, MAP_PRIVATE, fd, (off_t)s->slice_off);
    if (base == MAP_FAILED) { res->mmap_errno = errno; close(fd); res->ms = now_ms() - t0; return -1; }

    uint8_t *orig = mmap(NULL, s->cryptsize, PROT_READ, MAP_PRIVATE, fd, (off_t)(s->slice_off + s->cryptoff));
    uint8_t *dec = out;
    bool dec_owned = false;
    if (orig == MAP_FAILED) {
        munmap(base, map_len); close(fd); res->mmap_errno = EIO; return -1;
    }
    if (!dec) {
        dec = malloc(s->cryptsize);
        dec_owned = true;
    }
    if (!dec) {
        munmap(orig, s->cryptsize); munmap(base, map_len); close(fd); res->mmap_errno = EIO; return -1;
    }

    uint32_t cid = (mode == FP_MODE_R_CID2) ? 2 : 1;
    errno = 0;
    res->mremap_ret = do_mremap_encrypted(base + s->cryptoff, s->cryptsize, cid, s->cputype, s->cpusubtype);
    res->mremap_errno = res->mremap_ret == 0 ? 0 : errno;

    if (res->mremap_ret == 0) {
        uint64_t total = (s->cryptsize + pg - 1) / pg;
        res->pages_total = total;
        for (uint64_t i = 0; i < total; i++) {
            uint64_t off = i * pg;
            uint64_t n = (off + pg <= s->cryptsize) ? pg : (s->cryptsize - off);
            vm_size_t got = 0;
            kern_return_t kr = vm_read_overwrite(mach_task_self(), (vm_address_t)(base + s->cryptoff + off), (vm_size_t)n,
                                                 (vm_address_t)(dec + off), &got);
            if (kr == KERN_SUCCESS && got == n) {
                res->pages_ok++;
            } else {
                if (!res->first_fail_kr) { res->first_fail_kr = kr ? kr : -1; res->first_fail_off = s->cryptoff + off; }
                memset(dec + off, 0, n);
            }
        }
        res->changed = false;
        analyze_pair(orig, dec, s->cryptsize,
                     &res->ret_before, &res->ret_after,
                     &res->ent_before, &res->ent_after, &res->changed);
    } else {
        res->ret_before = code_words(orig, s->cryptsize);
        res->ent_before = entropy(orig, s->cryptsize);
    }

    munmap(orig, s->cryptsize);
    if (dec_owned) free(dec);
    munmap(base, map_len);
    close(fd);
    res->ms = now_ms() - t0;
    return (res->mremap_ret == 0 && res->pages_ok == res->pages_total && res->changed) ? 0 : -1;
}

void fp_attempt_describe(const fp_attempt_t *a, char *buf, size_t len) {
    char pages[48];
    char firstfail[48];
    if (a->pages_total) {
        snprintf(pages, sizeof pages, "%llu/%llu",
                 (unsigned long long)a->pages_ok, (unsigned long long)a->pages_total);
        snprintf(firstfail, sizeof firstfail, "kr%d@0x%llx",
                 a->first_fail_kr, (unsigned long long)a->first_fail_off);
    } else {
        snprintf(pages, sizeof pages, "n/a");
        snprintf(firstfail, sizeof firstfail, "n/a");
    }
    snprintf(buf, len,
             "%s%s: sig=%s mmap=%s mremap=%d(errno %d %s) pages=%s firstfail=%s changed=%d "
             "code-words %u->%u entropy %.3f->%.3f (%.0f ms)",
             fp_mode_name(a->mode), a->addsigs ? "+sigs" : "",
             a->addsigs ? (a->sig_errno ? strerror(a->sig_errno) : "ok") : "-",
             a->mmap_errno ? strerror(a->mmap_errno) : "ok",
             a->mremap_ret, a->mremap_errno, a->mremap_errno ? strerror(a->mremap_errno) : "ok",
             pages, firstfail, a->changed,
             a->ret_before, a->ret_after, a->ent_before, a->ent_after, a->ms);
}

// 判定：熵 < 7.5 且代码字增加，或熵降幅 > 0.25
static bool attempt_looks_decrypted(const fp_attempt_t *a) {
    if (a->mremap_ret != 0 || a->pages_ok != a->pages_total || !a->changed) return false;
    if (a->ent_after <= 0.001) return false;
    if (a->ent_after < 7.5 && a->ret_after > a->ret_before) return true;
    return a->ent_before > 7.9 && a->ent_after < a->ent_before - 0.25;
}

int fp_probe_file(const char *path, const int *modes, int nmodes, fp_log_t log, void *ctx) {
    fp_slice_t sl[FP_MAX_SLICES]; int n = 0; char err[256] = {0};
    if (fp_parse(path, sl, FP_MAX_SLICES, &n, err, sizeof err) != 0) { logf_(log, ctx, "  parse failed: %s", err); return -1; }
    int successes = 0;
    for (int i = 0; i < n; i++) {
        const fp_slice_t *s = &sl[i];
        logf_(log, ctx, "  slice[%d] cpu=0x%x/0x%x type=%u off=0x%llx enc=%d cryptoff=0x%x cryptsize=0x%x cryptid=%u cs=0x%x+0x%x",
              i, s->cputype, s->cpusubtype, s->filetype, (unsigned long long)s->slice_off, s->has_enc,
              s->cryptoff, s->cryptsize, s->cryptid, s->cs_off, s->cs_size);
        if (!s->has_enc || s->cryptid == 0) continue;
        for (int m = 0; m < nmodes; m++) {
            for (int sig = 0; sig < 2; sig++) {
                fp_attempt_t a; char d[512];
                fp_attempt(path, s, modes[m], sig, NULL, &a);
                fp_attempt_describe(&a, d, sizeof d);
                bool ok = attempt_looks_decrypted(&a);
                if (ok) successes++;
                logf_(log, ctx, "    %s %s", ok ? "[DECRYPTED]" : "[--]", d);
            }
        }
    }
    return successes;
}

#pragma mark - decrypt to file

static int copy_file(const char *src, const char *dst) {
    if (access(dst, F_OK) != 0 && clonefile(src, dst, 0) == 0) return 0;

    int in = open(src, O_RDONLY);
    if (in < 0) return -1;
    struct stat st; fstat(in, &st);
    int out = open(dst, O_WRONLY | O_CREAT | O_TRUNC, (st.st_mode & 0777) | 0600);
    if (out < 0) { close(in); return -1; }
    uint8_t *buf = malloc(1 << 20);
    if (!buf) { close(in); close(out); return -1; }
    ssize_t r; int rc = 0;
    while ((r = read(in, buf, 1 << 20)) > 0) if (write(out, buf, (size_t)r) != r) { rc = -1; break; }
    if (r < 0) rc = -1;
    free(buf); close(in); close(out);
    return rc;
}

// 六种组合依次试，成功后 pwrite 明文并清零 cryptid
int fp_decrypt_file(const char *in_path, const char *out_path, fp_log_t log,
                    bool (*should_cancel)(void *), void *ctx) {
    fp_slice_t sl[FP_MAX_SLICES]; int n = 0; char err[256] = {0};
    if (fp_parse(in_path, sl, FP_MAX_SLICES, &n, err, sizeof err) != 0) { logf_(log, ctx, "  parse failed: %s", err); return -1; }
    bool any = false;
    for (int i = 0; i < n; i++) if (sl[i].has_enc && sl[i].cryptid) any = true;
    if (!any) return 1;
    if (strcmp(in_path, out_path) != 0 && copy_file(in_path, out_path) != 0) { logf_(log, ctx, "  copy failed: %s", strerror(errno)); return -1; }

    int out = open(out_path, O_RDWR);
    if (out < 0) { logf_(log, ctx, "  open out: %s", strerror(errno)); return -1; }
    const int order[][2] = {
        {FP_MODE_R_CID2, 0}, {FP_MODE_R_CID2, 1},
        {FP_MODE_RX_CID1, 0}, {FP_MODE_RX_CID1, 1},
        {FP_MODE_R_CID1, 0}, {FP_MODE_R_CID1, 1},
    };
    int rc = 0;
    bool in_place = strcmp(in_path, out_path) == 0;
    for (int i = 0; i < n && rc == 0; i++) {
        const fp_slice_t *s = &sl[i];
        if (!s->has_enc || s->cryptid == 0) continue;

        logf_(log, ctx, "  slice[%d] cpu=0x%x/0x%x cryptoff=0x%x cryptsize=0x%x cryptid=%u cs=0x%x+0x%x",
              i, s->cputype, s->cpusubtype, s->cryptoff, s->cryptsize, s->cryptid, s->cs_off, s->cs_size);

        uint8_t *dec = NULL;
        bool dec_mapped = false;
        struct stat ost;
        bool out_big_enough = fstat(out, &ost) == 0 &&
            (uint64_t)ost.st_size >= (uint64_t)s->slice_off + s->cryptoff + s->cryptsize;
        if (!in_place && out_big_enough) {
            uint8_t *mapped = mmap(NULL, s->cryptsize, PROT_READ | PROT_WRITE, MAP_SHARED,
                                   out, (off_t)(s->slice_off + s->cryptoff));
            if (mapped != MAP_FAILED) { dec = mapped; dec_mapped = true; }
        }
        if (!dec) {
            dec = malloc(s->cryptsize);
            if (!dec) {
                logf_(log, ctx, "  out of memory for slice %d (%u bytes)", i, s->cryptsize);
                rc = -1;
                break;
            }
        }

        bool done = false;
        bool cancelled = false;
        for (size_t k = 0; k < sizeof order / sizeof order[0] && !done; k++) {
            if (should_cancel && should_cancel(ctx)) { cancelled = true; break; }
            fp_attempt_t a; char d[512];
            fp_attempt(in_path, s, order[k][0], order[k][1], dec, &a);
            fp_attempt_describe(&a, d, sizeof d);
            done = attempt_looks_decrypted(&a);
            logf_(log, ctx, "  slice[%d] %s %s", i, done ? "[DECRYPTED]" : "[--]", d);
        }
        if (cancelled) {
            if (dec_mapped) munmap(dec, s->cryptsize); else free(dec);
            rc = -2;
            break;
        }
        if (!done) {
            if (dec_mapped) munmap(dec, s->cryptsize); else free(dec);
            rc = -1;
            break;
        }
        uint32_t zero = 0;
        bool body_written = dec_mapped ||
            pwrite_full(out, dec, s->cryptsize, (off_t)(s->slice_off + s->cryptoff));
        if (!body_written ||
            !pwrite_full(out, &zero, 4, (off_t)(s->enc_lc_off + offsetof(struct encryption_info_command, cryptid)))) {
            logf_(log, ctx, "  write failed: %s", strerror(errno)); rc = -1;
        }
        if (dec_mapped) {
            if (rc == 0 && msync(dec, s->cryptsize, MS_SYNC) != 0) {
                logf_(log, ctx, "  msync failed: %s", strerror(errno));
                rc = -1;
            }
            munmap(dec, s->cryptsize);
        } else free(dec);
    }
    if (rc == 0 && fsync(out) != 0) { logf_(log, ctx, "  sync failed: %s", strerror(errno)); rc = -1; }
    close(out);
    return rc;
}
"""#

    private static let code8 = #"""
// 本项目 FPBridge.c
// 作用：Swift 侧的 C 桥 —— zip 解包/打包、FTS 遍历解密、执行内存检查、raw deflate。

#include "FPBridge.h"

#include <sys/mman.h>
#include <errno.h>
#include "fpcore.h"
#include "zipio.h"
#include "zip.h"
#include <time.h>

#include <errno.h>
#include <fts.h>
#include <limits.h>
#include <stdio.h>
#include <string.h>
#include <sys/stat.h>
#include <unistd.h>
#include <fcntl.h>
#include <stdlib.h>
#include <zlib.h>

#define FP_DEFLATE_CHUNK (256 * 1024)

int fp_deflate_fd(const char *srcPath, int outFd, int level,
                  uint32_t *crcOut, uint64_t *usizeOut, uint64_t *csizeOut,
                  char *err, int errlen) {
    if (!srcPath || outFd < 0) {
        if (err && errlen > 0) snprintf(err, (size_t)errlen, "missing argument");
        return -1;
    }
    int ifd = open(srcPath, O_RDONLY);
    if (ifd < 0) {
        if (err && errlen > 0) snprintf(err, (size_t)errlen, "open %s: %s", srcPath, strerror(errno));
        return -1;
    }
    uint8_t *in = malloc(FP_DEFLATE_CHUNK);
    uint8_t *out = malloc(FP_DEFLATE_CHUNK);
    if (!in || !out) {
        free(in); free(out); close(ifd);
        if (err && errlen > 0) snprintf(err, (size_t)errlen, "out of memory");
        return -1;
    }

    z_stream zs; memset(&zs, 0, sizeof zs);
    if (deflateInit2(&zs, level, Z_DEFLATED, -MAX_WBITS, 8, Z_DEFAULT_STRATEGY) != Z_OK) {
        free(in); free(out); close(ifd);
        if (err && errlen > 0) snprintf(err, (size_t)errlen, "deflateInit2 failed");
        return -1;
    }

    uLong checksum = crc32(0, Z_NULL, 0);
    uint64_t usize = 0, csize = 0;
    ssize_t r; int flush = Z_NO_FLUSH; int rc = 0;

    do {
        r = read(ifd, in, FP_DEFLATE_CHUNK);
        if (r < 0) { rc = -1; break; }
        if (r > 0) {
            checksum = crc32(checksum, in, (uInt)r);
            usize += (uint64_t)r;
        }
        zs.next_in = in;
        zs.avail_in = (uInt)r;
        flush = (r == 0) ? Z_FINISH : Z_NO_FLUSH;
        do {
            zs.next_out = out;
            zs.avail_out = FP_DEFLATE_CHUNK;
            if (deflate(&zs, flush) == Z_STREAM_ERROR) { rc = -1; break; }
            size_t produced = FP_DEFLATE_CHUNK - zs.avail_out;
            if (produced > 0) {
                size_t written = 0;
                while (written < produced) {
                    ssize_t w = write(outFd, out + written, produced - written);
                    if (w <= 0) { rc = -1; break; }
                    written += (size_t)w;
                }
                csize += produced;
            }
            if (rc != 0) break;
        } while (zs.avail_out == 0);
    } while (rc == 0 && flush != Z_FINISH);

    deflateEnd(&zs);
    close(ifd);
    free(in);
    free(out);

    if (rc != 0) {
        if (err && errlen > 0) snprintf(err, (size_t)errlen, "deflate failed");
        return -1;
    }
    if (crcOut) *crcOut = (uint32_t)checksum;
    if (usizeOut) *usizeOut = usize;
    if (csizeOut) *csizeOut = csize;
    return 0;
}

int fp_crc32_file(const char *path, uint32_t *crcOut, uint64_t *sizeOut) {
    if (!path) return -1;
    int fd = open(path, O_RDONLY);
    if (fd < 0) return -1;
    uint8_t *buffer = malloc(FP_DEFLATE_CHUNK);
    if (!buffer) { close(fd); return -1; }

    uLong checksum = crc32(0, Z_NULL, 0);
    uint64_t total = 0;
    ssize_t r;
    while ((r = read(fd, buffer, FP_DEFLATE_CHUNK)) > 0) {
        checksum = crc32(checksum, buffer, (uInt)r);
        total += (uint64_t)r;
    }
    int failed = r < 0;
    free(buffer);
    close(fd);
    if (failed) return -1;
    if (crcOut) *crcOut = (uint32_t)checksum;
    if (sizeOut) *sizeOut = total;
    return 0;
}

static void fp_quiet_log(void *ctx, const char *msg) {
    (void)ctx;
    (void)msg;
}

// IPA 解包
int fp_zip_unpack(const char *ipaPath, const char *destDir, char *err, int errlen) {
    if (!ipaPath || !destDir) {
        if (err && errlen > 0) snprintf(err, (size_t)errlen, "missing argument");
        return -1;
    }
    return zip_extract_all(ipaPath, destDir, err, errlen);
}

int fp_zip_pack(const char *srcDir, const char *outPath, char *err, int errlen) {
    if (!srcDir || !outPath) {
        if (err && errlen > 0) snprintf(err, (size_t)errlen, "missing argument");
        return -1;
    }
    return zip_create_from_dir(srcDir, outPath, err, errlen);
}

int fp_probe_one(const char *path) {
    if (!path) return -1;
    int modes[] = { FP_MODE_R_CID2 };
    return fp_probe_file(path, modes, 1, fp_quiet_log, NULL);
}

typedef struct {
    fp_progress_cb entry_cb;
    fp_line_cb line_cb;
    fp_cancel_cb cancel_cb;
    void *user;
} fp_tree_ctx_t;

static void tree_log(void *ctx, const char *msg) {
    fp_tree_ctx_t *c = (fp_tree_ctx_t *)ctx;
    if (c && c->line_cb && msg) c->line_cb(c->user, msg);
}

static bool tree_cancel(void *ctx) {
    fp_tree_ctx_t *c = (fp_tree_ctx_t *)ctx;
    if (c && c->cancel_cb) return c->cancel_cb(c->user);
    return false;
}

static bool skip_subtree(FTS *fts, FTSENT *entry) {
    if (entry->fts_info != FTS_D) return false;
    if (entry->fts_level == 1 && strcmp(entry->fts_name, "Watch") == 0) {
        fts_set(fts, entry, FTS_SKIP);
    }
    return true;
}

int fp_count_targets(const char *appDir, int64_t *bytes) {
    if (bytes) *bytes = 0;
    if (!appDir) return 0;

    char *paths[2] = { (char *)appDir, NULL };
    FTS *fts = fts_open(paths, FTS_PHYSICAL | FTS_NOCHDIR, NULL);
    if (!fts) return 0;

    int count = 0;
    int64_t total = 0;
    FTSENT *entry;
    while ((entry = fts_read(fts)) != NULL) {
        if (skip_subtree(fts, entry)) continue;
        if (entry->fts_info != FTS_F) continue;
        if (!fp_is_macho(entry->fts_path)) continue;
        count++;
        if (entry->fts_statp) total += (int64_t)entry->fts_statp->st_size;
    }
    fts_close(fts);
    if (bytes) *bytes = total;
    return count;
}

// 从 app 目录遍历所有 Mach-O，逐个解密
int fp_decrypt_tree(const char *appDir,
                    fp_progress_cb cb,
                    fp_line_cb line,
                    fp_cancel_cb shouldCancel,
                    void *ctx,
                    int *failed,
                    int *skipped,
                    char *err,
                    int errlen) {
    if (failed) *failed = 0;
    if (skipped) *skipped = 0;
    if (!appDir) {
        if (err && errlen > 0) snprintf(err, (size_t)errlen, "missing app dir");
        return -1;
    }

    fp_tree_ctx_t tree = { cb, line, shouldCancel, ctx };

    char *paths[2] = { (char *)appDir, NULL };
    FTS *fts = fts_open(paths, FTS_PHYSICAL | FTS_NOCHDIR, NULL);
    if (!fts) {
        if (err && errlen > 0) snprintf(err, (size_t)errlen, "fts_open: %s", strerror(errno));
        return -1;
    }

    size_t baseLen = strlen(appDir);
    int done = 0, fail = 0, skip = 0;
    FTSENT *entry;

    while ((entry = fts_read(fts)) != NULL) {
        if (shouldCancel && shouldCancel(ctx)) { done = -2; break; }
        if (skip_subtree(fts, entry)) continue;
        if (entry->fts_info != FTS_F) continue;
        if (!fp_is_macho(entry->fts_path)) continue;

        const char *rel = entry->fts_path + baseLen;
        while (*rel == '/') rel++;

        int64_t size = entry->fts_statp ? (int64_t)entry->fts_statp->st_size : 0;

        if (line) line(ctx, rel);

        char tmp[PATH_MAX];
        int n = snprintf(tmp, sizeof tmp, "%s.fpdec", entry->fts_path);
        if (n <= 0 || (size_t)n >= sizeof tmp) {
            fail++;
            if (cb) cb(ctx, rel, -1, size);
            continue;
        }

        int r = fp_decrypt_file(entry->fts_path, tmp, tree_log, tree_cancel, &tree);
        if (r == 0) {
            if (rename(tmp, entry->fts_path) == 0) done++;
            else { unlink(tmp); fail++; if (cb) cb(ctx, rel, -1, size); continue; }
            if (cb) cb(ctx, rel, 0, size);
        } else if (r == -2) {
            unlink(tmp);
            done = -2;
            break;
        } else {
            unlink(tmp);
            if (r == 1) { skip++; if (cb) cb(ctx, rel, 1, size); }
            else { fail++; if (cb) cb(ctx, rel, -1, size); }
        }
    }

    fts_close(fts);
    if (failed) *failed = fail;
    if (skipped) *skipped = skip;
    if (done == -2) return -2;
    return done;
}

// 检查能否 mmap 可执行内存（dynamic-codesigning）
int fp_exec_memory_available(void) {
    void *p = mmap(NULL, 0x4000, PROT_READ | PROT_WRITE | PROT_EXEC,
                   MAP_PRIVATE | MAP_ANON, -1, 0);
    if (p != MAP_FAILED) { munmap(p, 0x4000); return 1; }
    p = mmap(NULL, 0x4000, PROT_READ | PROT_WRITE | PROT_EXEC,
             MAP_PRIVATE | MAP_ANON | MAP_JIT, -1, 0);
    if (p != MAP_FAILED) { munmap(p, 0x4000); return 1; }
    return 0;
}

struct fp_zipwriter {
    zipFile file;
    int failed;
};

static void fp_zipwriter_set_time(zip_fileinfo *info, int64_t mtime) {
    time_t raw = (time_t)mtime;
    struct tm value;
    if (mtime <= 0 || localtime_r(&raw, &value) == NULL) {
        info->tmz_date.tm_year = 1980;
        info->tmz_date.tm_mon = 0;
        info->tmz_date.tm_mday = 1;
        info->tmz_date.tm_hour = 0;
        info->tmz_date.tm_min = 0;
        info->tmz_date.tm_sec = 0;
        return;
    }
    int year = value.tm_year + 1900;
    if (year < 1980) year = 1980;
    if (year > 2044) year = 2044;
    info->tmz_date.tm_year = year;
    info->tmz_date.tm_mon = value.tm_mon;
    info->tmz_date.tm_mday = value.tm_mday;
    info->tmz_date.tm_hour = value.tm_hour;
    info->tmz_date.tm_min = value.tm_min;
    info->tmz_date.tm_sec = value.tm_sec;
}

static int fp_zipwriter_begin(fp_zipwriter *writer, const char *name, int method, int raw,
                              int level, uint32_t mode, int64_t mtime, int isDirectory) {
    if (!writer || writer->failed) return -1;
    zip_fileinfo info;
    memset(&info, 0, sizeof info);
    fp_zipwriter_set_time(&info, mtime);
    info.external_fa = ((uint32_t)mode << 16) | (isDirectory ? 0x10 : 0);
    int status = zipOpenNewFileInZip4_64(
        writer->file, name, &info,
        NULL, 0, NULL, 0, NULL,
        method, level, raw,
        -MAX_WBITS, 8, Z_DEFAULT_STRATEGY,
        NULL, 0, 0x031E, 0, 1
    );
    if (status != ZIP_OK) {
        writer->failed = 1;
        return -1;
    }
    return 0;
}

fp_zipwriter *fp_zipwriter_open(const char *path) {
    if (!path) return NULL;
    zipFile file = zipOpen64(path, APPEND_STATUS_CREATE);
    if (!file) return NULL;
    fp_zipwriter *writer = calloc(1, sizeof(*writer));
    if (!writer) { zipClose(file, NULL); return NULL; }
    writer->file = file;
    return writer;
}

int fp_zipwriter_add_raw(fp_zipwriter *writer, const char *name, int method,
                         uint32_t crc, uint64_t uncompressedSize,
                         int srcFd, uint64_t srcOffset, uint64_t compressedSize,
                         uint32_t mode, int64_t mtime) {
    if (!writer || !name || srcFd < 0) return -1;
    if (fp_zipwriter_begin(writer, name, method, 1, 1, mode, mtime, 0) != 0) return -1;

    uint8_t *buffer = malloc(FP_DEFLATE_CHUNK);
    if (!buffer) { writer->failed = 1; return -1; }

    uint64_t remaining = compressedSize;
    uint64_t offset = srcOffset;
    while (remaining > 0) {
        size_t want = (size_t)(remaining < FP_DEFLATE_CHUNK ? remaining : FP_DEFLATE_CHUNK);
        ssize_t got = pread(srcFd, buffer, want, (off_t)offset);
        if (got <= 0) { free(buffer); writer->failed = 1; return -1; }
        if (zipWriteInFileInZip(writer->file, buffer, (unsigned)got) != ZIP_OK) {
            free(buffer);
            writer->failed = 1;
            return -1;
        }
        remaining -= (uint64_t)got;
        offset += (uint64_t)got;
    }
    free(buffer);

    if (zipCloseFileInZipRaw64(writer->file, uncompressedSize, (uLong)crc) != ZIP_OK) {
        writer->failed = 1;
        return -1;
    }
    return 0;
}

int fp_zipwriter_add_file(fp_zipwriter *writer, const char *name, const char *srcPath,
                          uint32_t mode, int64_t mtime, int level) {
    if (!writer || !name || !srcPath) return -1;
    int fd = open(srcPath, O_RDONLY);
    if (fd < 0) return -1;
    if (fp_zipwriter_begin(writer, name, Z_DEFLATED, 0, level, mode, mtime, 0) != 0) {
        close(fd);
        return -1;
    }

    uint8_t *buffer = malloc(FP_DEFLATE_CHUNK);
    if (!buffer) { close(fd); writer->failed = 1; return -1; }

    int status = 0;
    ssize_t got;
    while ((got = read(fd, buffer, FP_DEFLATE_CHUNK)) > 0) {
        if (zipWriteInFileInZip(writer->file, buffer, (unsigned)got) != ZIP_OK) { status = -1; break; }
    }
    if (got < 0) status = -1;

    free(buffer);
    close(fd);
    if (status != 0) { writer->failed = 1; return -1; }
    if (zipCloseFileInZip(writer->file) != ZIP_OK) { writer->failed = 1; return -1; }
    return 0;
}

int fp_zipwriter_add_data(fp_zipwriter *writer, const char *name, const void *bytes, int length,
                          uint32_t mode, int64_t mtime) {
    if (!writer || !name || length < 0) return -1;
    if (fp_zipwriter_begin(writer, name, 0, 0, 1, mode, mtime, 0) != 0) return -1;
    if (length > 0 && zipWriteInFileInZip(writer->file, bytes, (unsigned)length) != ZIP_OK) {
        writer->failed = 1;
        return -1;
    }
    if (zipCloseFileInZip(writer->file) != ZIP_OK) { writer->failed = 1; return -1; }
    return 0;
}

int fp_zipwriter_add_dir(fp_zipwriter *writer, const char *name, uint32_t mode, int64_t mtime) {
    if (!writer || !name) return -1;
    if (fp_zipwriter_begin(writer, name, 0, 0, 1, mode, mtime, 1) != 0) return -1;
    if (zipCloseFileInZip(writer->file) != ZIP_OK) { writer->failed = 1; return -1; }
    return 0;
}

int fp_zipwriter_close(fp_zipwriter *writer, char *err, int errlen) {
    if (!writer) {
        if (err && errlen > 0) snprintf(err, (size_t)errlen, "missing writer");
        return -1;
    }
    int status = writer->failed ? -1 : 0;
    if (zipClose(writer->file, NULL) != ZIP_OK) status = -1;
    free(writer);
    if (status != 0 && err && errlen > 0) snprintf(err, (size_t)errlen, "zip close failed");
    return status;
}

void fp_zipwriter_abort(fp_zipwriter *writer) {
    if (!writer) return;
    zipClose(writer->file, NULL);
    free(writer);
}
"""#

}
struct CodeSampleView: View {
    @EnvironmentObject private var themeManager: ThemeManager
    @Environment(\.colorScheme) private var colorScheme

    @State private var index = CodeSamples.all.firstIndex(where: { $0.name == "FPBridge.c" }) ?? 0
    @State private var copied = false

    private var sample: CodeSample { CodeSamples.all[index] }

    private var lines: [String] {
        var all = sample.code.split(separator: "\n", omittingEmptySubsequences: false).map(String.init)
        if all.last?.isEmpty == true { all.removeLast() }
        return all
    }

    private var highlighted: [AttributedString] {
        SourceSyntaxHighlighter.lines(
            text: lines.joined(separator: "\n"),
            fileName: sample.name,
            isDark: colorScheme == .dark
        )
    }

    private var gutterWidth: CGFloat {
        CGFloat(max(2, String(lines.count).count)) * 7.5 + 10
    }

    var body: some View {
        header
        .background(themeManager.surfaceSecondary, in: RoundedRectangle(cornerRadius: 10))
        .overlay(
            RoundedRectangle(cornerRadius: 10)
                .strokeBorder(themeManager.borderSecondary.opacity(0.35), lineWidth: 0.5)
        )
        .animation(.easeInOut(duration: 0.2), value: index)
    }

    private var header: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 8) {
                Text(sample.note)
                    .font(.app(size: 10))
                    .foregroundStyle(themeManager.textSecondary)
                    .lineLimit(1)

                Spacer(minLength: 0)

                Text("\(lines.count) 行")
                Text("·")
                Text(sample.code.utf8.count.formatted(.byteCount(style: .file)))
                Text("·")
                Text(extensionName)
                    .font(.system(size: 9, weight: .bold, design: .monospaced))
                    .foregroundStyle(themeManager.accentForeground)

                Button {
                    UIPasteboard.general.string = sample.code
                    withAnimation(.spring(response: 0.3, dampingFraction: 0.7)) { copied = true }
                    Task {
                        try? await Task.sleep(nanoseconds: 1_200_000_000)
                        await MainActor.run {
                            withAnimation(.easeOut(duration: 0.2)) { copied = false }
                        }
                    }
                } label: {
                    Image(systemName: copied ? "checkmark" : "doc.on.doc")
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(copied ? .green : themeManager.textSecondary)
                }
                .buttonStyle(.plain)
            }
            .font(.system(size: 10, design: .monospaced))
            .foregroundStyle(themeManager.textSecondary.opacity(0.75))
            .padding(.horizontal, 12)
            .padding(.top, 9)
            .padding(.bottom, 8)

            HStack(spacing: 0) {
                fileList
                Rectangle()
                    .fill(themeManager.borderSecondary.opacity(0.25))
                    .frame(width: 0.5)
                codeBody
            }
            .frame(height: 380)
        }
        .background(themeManager.accentColor.opacity(0.04))
    }

    private var fileList: some View {
        ScrollViewReader { proxy in
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 2) {
                    ForEach(CodeSamples.all) { item in
                        Button {
                            withAnimation(.easeInOut(duration: 0.2)) {
                                index = item.id
                                copied = false
                            }
                        } label: {
                            Text(item.name)
                                .font(.system(size: 9.5, weight: item.id == index ? .semibold : .regular, design: .monospaced))
                                .foregroundStyle(item.id == index ? themeManager.accentForeground : themeManager.textSecondary)
                                .lineLimit(1)
                                .minimumScaleFactor(0.75)
                                .padding(.horizontal, 8)
                                .padding(.vertical, 6)
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .background(
                                    item.id == index ? themeManager.accentColor.opacity(0.14) : Color.clear,
                                    in: RoundedRectangle(cornerRadius: 6)
                                )
                        }
                        .buttonStyle(.plain)
                        .id(item.id)
                    }
                }
                .padding(6)
            }
            .frame(width: 108)
            .onChange(of: index) { _, value in
                withAnimation(.easeInOut(duration: 0.2)) {
                    proxy.scrollTo(value, anchor: .center)
                }
            }
            .onAppear {
                proxy.scrollTo(index, anchor: .center)
            }
        }
    }

    private var codeBody: some View {
        TabView(selection: $index) {
            ForEach(CodeSamples.all) { item in
                page(item)
                    .tag(item.id)
            }
        }
        .tabViewStyle(.page(indexDisplayMode: .never))
        .overlay(alignment: .leading) { edgeHint(.left) }
        .overlay(alignment: .trailing) { edgeHint(.right) }
    }

    private enum Edge { case left, right }

    private func edgeHint(_ edge: Edge) -> some View {
        let isLeft = edge == .left
        let enabled = isLeft ? index > 0 : index < CodeSamples.all.count - 1
        return Button {
            guard enabled else { return }
            withAnimation(.easeInOut(duration: 0.2)) {
                index += isLeft ? -1 : 1
                copied = false
            }
        } label: {
            Image(systemName: isLeft ? "chevron.left" : "chevron.right")
                .font(.system(size: 12, weight: .bold))
                .foregroundStyle(enabled ? themeManager.accentForeground : themeManager.textSecondary.opacity(0.4))
                .frame(width: 24, height: 46)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .padding(isLeft ? .leading : .trailing, 4)
        .allowsHitTesting(enabled)
    }

    private func page(_ item: CodeSample) -> some View {
        let itemLines = splitLines(item.code)
        let itemHighlighted = SourceSyntaxHighlighter.lines(
            text: itemLines.joined(separator: "\n"),
            fileName: item.name,
            isDark: colorScheme == .dark
        )
        return ScrollView {
            LazyVStack(alignment: .leading, spacing: 0) {
                ForEach(Array(itemHighlighted.enumerated()), id: \.offset) { lineIndex, line in
                    HStack(alignment: .top, spacing: 8) {
                        Text("\(lineIndex + 1)")
                            .font(.system(size: 10, design: .monospaced))
                            .foregroundStyle(themeManager.textSecondary.opacity(0.32))
                            .frame(width: gutterWidth(for: itemLines.count), alignment: .trailing)
                        Text(line)
                            .font(.system(size: 12, design: .monospaced))
                            .fixedSize(horizontal: false, vertical: true)
                            .textSelection(.enabled)
                            .frame(maxWidth: .infinity, alignment: .leading)
                    }
                    .padding(.horizontal, 8)
                }
            }
            .padding(.vertical, 8)
        }
    }

    private func splitLines(_ code: String) -> [String] {
        var all = code.split(separator: "\n", omittingEmptySubsequences: false).map(String.init)
        if all.last?.isEmpty == true { all.removeLast() }
        return all
    }

    private func gutterWidth(for count: Int) -> CGFloat {
        CGFloat(max(2, String(count).count)) * 7.5 + 10
    }

    private var extensionName: String {
        let ext = (sample.name as NSString).pathExtension
        return ext.isEmpty ? "TXT" : ext.uppercased()
    }
}
