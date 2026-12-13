import SwiftUI
import UIKit

struct CodeSampleView: View {
    @EnvironmentObject private var themeManager: ThemeManager
    @State private var index = 0

    private struct Sample: Identifiable {
        let id: Int
        let name: String
        let note: String
        let code: String
    }

    private static let samples: [Sample] = [
        Sample(id: 0, name: "sinf_view.py", note: "pwn0rz · 解析 SINF", code: sinfViewCode),
        Sample(id: 1, name: "supf_view.py", note: "pwn0rz · 解析 SUPF", code: supfViewCode),
        Sample(id: 2, name: "fairfree.py", note: "FairFree · Frida attach", code: fairfreeCode),
        Sample(id: 3, name: "fprpc.c", note: "pwn0rz · MIG 502", code: fprpcCode),
        Sample(id: 4, name: "krt.h", note: "pwn0rz · 内核运行时符号", code: krtCode),
        Sample(id: 5, name: "main.c", note: "pwn0rz · uloader 节选", code: mainCode),
        Sample(id: 6, name: "fpcore.h", note: "本项目 · 模式与结构", code: fpcoreH),
        Sample(id: 7, name: "fpcore.c", note: "本项目 · mremap 与判定", code: fpcoreC),
        Sample(id: 8, name: "FPBridge.c", note: "本项目 · 树解密与打包", code: mainM)
    ]

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 8) {
                Menu {
                    ForEach(Self.samples) { sample in
                        Button {
                            index = sample.id
                        } label: {
                            Label(sample.name, systemImage: sample.id == index ? "checkmark" : "doc.text")
                        }
                    }
                } label: {
                    HStack(spacing: 4) {
                        Text(Self.samples[index].name)
                            .font(.system(size: 11, weight: .semibold, design: .monospaced))
                        Image(systemName: "chevron.down")
                            .font(.system(size: 8, weight: .bold))
                    }
                    .foregroundStyle(themeManager.accentForeground)
                }
                Text(Self.samples[index].note)
                    .font(.app(size: 10))
                    .foregroundStyle(themeManager.textSecondary)
                Spacer()
                Button {
                    UIPasteboard.general.string = Self.samples[index].code
                } label: {
                    Image(systemName: "doc.on.doc")
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(themeManager.textSecondary)
                }
                .buttonStyle(.plain)
            }

            ScrollView([.horizontal, .vertical]) {
                HStack(alignment: .top, spacing: 10) {
                    Text(lineNumbers)
                        .font(.system(size: 10, design: .monospaced))
                        .foregroundStyle(themeManager.textSecondary.opacity(0.55))
                        .multilineTextAlignment(.trailing)
                        .fixedSize(horizontal: true, vertical: true)
                    Text(Self.samples[index].code)
                        .font(.system(size: 10, design: .monospaced))
                        .foregroundStyle(themeManager.textPrimary)
                        .textSelection(.enabled)
                        .fixedSize(horizontal: true, vertical: true)
                }
            }
            .frame(maxHeight: 340)
            .padding(8)
            .background(themeManager.surfaceSecondary, in: RoundedRectangle(cornerRadius: 8))
        }
    }

    private var lineNumbers: String {
        let count = Self.samples[index].code.components(separatedBy: "\n").count
        return (1...count).map(String.init).joined(separator: "\n")
    }

    private static let sinfViewCode = #"""
#! /usr/bin/env python3

from typing import Tuple
import struct

def read_ltv(buff : bytes) -> Tuple[int,str,bytes]:
    assert(len(buff) >= 8)
    (l,t) = struct.unpack('>I4s',buff[0:8])
    assert(l <= len(buff))
    return (l,t.decode(),buff[8:l])

def read_kv(buff : bytes) -> Tuple[str,bytes]:
    assert(len(buff) >= 8)
    (key,) = struct.unpack('>4s',buff[0:4])
    return (key.decode(),buff[4:8])

def dump_sinf(filename : str):
    f = open(filename,'rb')
    buff : bytes = f.read()
    f.close()

    sinf = {}
    pos = 0
    (length,magic,_) = read_ltv(buff[pos:])
    assert(magic == 'sinf')
    pos += 8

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
    while pos < len(schi_data):
        (length,magic,data) = read_ltv(schi_data[pos:])
        schi[magic] = data
        pos += length

    pos = 0
    righ = {}
    for k in schi:
        if k == 'righ':
            righ_data = schi['righ']
            while pos < len(righ_data):
                (kname,val) = read_kv(righ_data[pos:pos+8])
                pos += 8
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

    print('sinf.sign:',sinf['sign'].hex())

if __name__ == '__main__':
    import sys
    if len(sys.argv) <= 1:
        print(f'usage: {sys.argv[0]} /path/to/xxx.sinf')
        sys.exit(1)
    else:
        dump_sinf(sys.argv[1])
"""#

    private static let supfViewCode = #"""
#! /usr/bin/env python3

import struct
from sys import argv
from OpenSSL import crypto
from typing import Tuple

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

def dump_supf(filename : str):
    f = open(filename,'rb')
    buff : bytes = f.read()
    f.close()

    magic = buff[0:4]
    assert(magic == b'\x03507')

    pos = buff[4:]
    (length,segs) = read_lv(pos)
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
    (length,seg_data) = read_lv(pos)
    print('Fairplay ',end='')
    cert = crypto.load_certificate(crypto.FILETYPE_ASN1,seg_data)
    dumps = crypto.dump_certificate(crypto.FILETYPE_TEXT,cert)
    print(dumps.decode())

    pos = pos[length + 4:]
    (length,seg_data) = read_lv(pos)
    print('RSA Signature:',seg_data.hex())

if __name__ == '__main__':
    import sys
    if len(sys.argv) <= 1:
        print(f'usage: {sys.argv[0]} /path/to/xxx.supf')
        sys.exit(1)
    else:
        dump_supf(sys.argv[1])
"""#

    private static let fairfreeCode = #"""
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

    private static let fprpcCode = #"""
#include <stdio.h>
#include <stdint.h>
#include <stdlib.h>
#include <mach/mach.h>
#include <CommonCrypto/CommonCrypto.h>
#include <ctype.h>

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

int fairplay_rpc(mach_port_t fp_port, const char *filepath, struct FPResponse *res){
    union Message { struct FPRequest In; struct FPResponse Out; };
    union Message msg;
    bzero(&msg,sizeof(msg));
    struct FPRequest *req = &msg.In;

    req->header.msgh_bits = MACH_MSGH_BITS_COMPLEX | MACH_MSGH_BITS(19, MACH_MSG_TYPE_MAKE_SEND);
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
    if(MACH_MSG_SUCCESS != (err = mach_msg(&req->header,
        MACH_SEND_MSG | MACH_RCV_MSG | MACH_MSG_OPTION_NONE,
        req->header.msgh_size, sizeof(struct FPResponse),
        mig_get_reply_port(), MACH_MSG_TIMEOUT_NONE, MACH_PORT_NULL))){
        printf("[!] failed to send/recv unfreed mig requets : %s\n", mach_error_string(err));
        return -1;
    }
    memcpy(res,&msg.Out,sizeof(struct FPResponse));
    printf("[+] mig requests success\n");
    return 0;
}

int main(int argc,char *argv[]){
    if(argc != 2){
        printf("[!] usage : %s : /path/to/executable",argv[0]);
        return 0;
    }
    mach_port_t unfreed_port = 0xa03;
    if(KERN_SUCCESS != host_get_unfreed_port(mach_host_self(),&unfreed_port)){
        printf("[!]failed to get unfreed port\n");
        return -1;
    }
    printf("[+] got unfreed port : %#x\n",unfreed_port);

    struct FPResponse res;
    fairplay_rpc(unfreed_port,argv[1],&res);

    printf("size : %#x, id : %d, ool vm1 : %p, size = %#x, ool vm2 : %p, size = %#x\n",
        res.header.msgh_size,res.header.msgh_id,
        res.ool1.address,res.ool1.size,res.ool2.address,res.ool2.size);

    if(res.header.msgh_size <= 0x24){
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

    private static let krtCode = #"""
#ifndef ULOADER_KRT_H
#define ULOADER_KRT_H

#include <mach/mach.h>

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
int fp_sysctlbyname(const char *name, void *oldp, size_t *oldlenp, void *newp, size_t newlen);
void clock_get_calendar_microtime(uint32_t *secs, uint32_t *microsecs);

void *fp_host_priv_self();
kern_return_t fp_host_get_special_port(void *host_priv, int node, int which, mach_port_t *port);
void *fp_mig_get_reply_port();
mach_msg_return_t mach_msg_rpc_from_kernel_proper(mach_msg_header_t *msg,
                                                  mach_msg_size_t send_size,
                                                  mach_msg_size_t rcv_size);

kern_return_t kmem_alloc(void *map, vm_offset_t *addrp, vm_size_t size, uint32_t tag);
void kmem_free(void *map, vm_offset_t addr, vm_size_t size);
kern_return_t vm_map_copyin(void *src_map, vm_map_address_t src_addr,
                            vm_map_size_t len, boolean_t src_destroy, uint64_t *copy_result);
kern_return_t vm_map_copyout(void *dst_map, vm_map_address_t *dst_addr, void *copy);
void vm_map_copy_discard(void *copy);
kern_return_t vm_map_wire(void *map, vm_map_offset_t start, vm_map_offset_t end,
                          vm_prot_t access_type, boolean_t user_wire);
kern_return_t fp_vm_deallocate(mach_port_t task, vm_address_t address, vm_size_t size);

int aes_decrypt_key(const unsigned char *key, int key_len, void *ctx);
int aes_decrypt_cbc(const unsigned char *in_blk, const unsigned char *in_iv,
                    unsigned int num_blk, unsigned char *out_blk, void *ctx);

void *IOMalloc(vm_size_t size);
void *IOMallocAligned(vm_size_t size, vm_offset_t alignment);
void IOFree(void *addr, size_t size);
void IOFreeAligned(void *addr, size_t size);

void *IOService_serviceMatching(const char *class_name, void *table);
void *IOService_waitForService(void *matching, mach_timespec_t *timeout);

#define IOAES_ACC_VTABLE_COUNT 512
struct IOAESAccelerator {
  uint64_t *vtable;
  uint64_t field;
};

int IOAESAccelerator_performAES(struct IOAESAccelerator *aesAcc,
                                void *memDescIn, void *memDescOut,
                                unsigned long long size, void *iv,
                                uint32_t operation, void *key_data,
                                unsigned long long unk, unsigned long long unk2,
                                void (*cb)(void *, int), void *arg);

#define IOBUFFMEM_DESC_VTABLE_COUNT 512
struct IOBufferMemoryDescriptor {
  uint64_t *vtable;
  void *buff;
  size_t capacity;
};

struct IOBufferMemoryDescriptor *IOBufferMemoryDescriptor_inTaskWithOptions(
    uint32_t task, uint32_t options, vm_size_t capacity, vm_offset_t alignment);
uint32_t IOBufferMemoryDescriptor_prepare(struct IOBufferMemoryDescriptor *desc, uint32_t direction);
void *IOBufferMemoryDescriptor_getVirtualAddress(struct IOBufferMemoryDescriptor *desc);

#endif // ULOADER_KRT_H
"""#

    private static let mainCode = #"""
struct symbol_register {
  const char *symbol;
  const void *func;
};

#define SYM_REG_COUNT_MAX 4096
uint64_t g_image_slide;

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
    {"_mach_msg_rpc_from_kernel_proper", (void *)mach_msg_rpc_from_kernel_proper},
    {"_ipc_port_release_send", (void *)ipc_port_release_send},
    {"_kmem_alloc", (void *)kmem_alloc},
    {"_kmem_free", (void *)kmem_free},
    {"_vm_map_copyin", (void *)vm_map_copyin},
    {"_vm_map_copyout", (void *)vm_map_copyout},
    {"_vm_map_copy_discard", (void *)vm_map_copy_discard},
    {"_vm_map_wire", (void *)vm_map_wire},
    {"_vm_map_unwire", (void *)vm_map_unwire},
    {"_vm_deallocate", (void *)fp_vm_deallocate},
    {"_aes_decrypt_key", (void *)aes_decrypt_key},
    {"_aes_decrypt_cbc", (void *)aes_decrypt_cbc},
    {"__ZN9IOService15serviceMatchingEPKcP12OSDictionary", (void *)IOService_serviceMatching},
    {"__ZN9IOService14waitForServiceEP12OSDictionaryP13mach_timespec", (void *)IOService_waitForService},
};

mach_vm_address_t stub_code_start;
mach_vm_size_t stub_code_size = mach_vm_round_page(SYM_REG_COUNT_MAX * 32);
mach_vm_allocate(mach_task_self(), &stub_code_start, stub_code_size, VM_FLAGS_ANYWHERE);

struct mach_header_64 *kext = macho_load_file(
    kext_path, &g_image_slide,
    ^const void *(const char *sym, const uint64_t *addr) {
      uint32_t i = 0;
      for (; i < SYM_REG_COUNT_MAX; i++) {
        if (!sym_regs[i].symbol) break;
        if (strcmp(sym_regs[i].symbol, sym) == 0) return (void *)sym_regs[i].func;
      }
      uint8_t stub_code[32] =
          "\x80\x00\x00\x58"   // LDR X0, #16
          "\xa8\x00\x00\x58"   // LDR X8, #20
          "\x00\x01\x1f\xd6"   // BR X8
          "\x1f\x20\x03\xd5"   // NOP
          "SYM_REG_" "HAN_DLR_";
      uint64_t *stub_datas = (uint64_t *)((uint8_t *)stub_code + 16);
      stub_datas[0] = 0xdeadbeef00000000 | i;
      stub_datas[1] = (uint64_t)unhandled_imports;
      memcpy((void *)(stub_code_start + i * 32), (void *)stub_code, 32);
      sym_regs[i].func = (const void *)(stub_code_start + i * 32);
      sym_regs[i + 1].symbol = NULL;
      sym_regs[i + 1].func = NULL;
      return sym_regs[i].func;
    });

macho_loaded_add_to_all_images(kext, kext_path);
mach_vm_protect(mach_task_self(), stub_code_start, stub_code_size, false,
                VM_PROT_READ | VM_PROT_EXECUTE);
krt_init((uint64_t)kext);

struct section_64 *sec_text = macho64_get_sec(kext, "__TEXT_EXEC", "__text");
struct trace_item *buff = malloc(sizeof(struct trace_item) * 1000000);
set_trace_buff(buff, 1000000);
uintptr_t sec_text_start = (uintptr_t)kext + sec_text->addr;
instrument_area((void *)sec_text_start, sec_text->size);

int ret = fairplay_init(kext);
"""#


    private static let fpcoreH = #"""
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

    private static let fpcoreC = #"""
typedef int (*mremap_encrypted_fn)(void *, size_t, uint32_t, uint32_t, uint32_t);

static int raw_mremap_encrypted(void *addr, size_t len, uint32_t cryptid,
                                uint32_t cputype, uint32_t cpusubtype) {
    register uint64_t x0 __asm__("x0") = (uint64_t)addr;
    register uint64_t x1 __asm__("x1") = (uint64_t)len;
    register uint64_t x2 __asm__("x2") = cryptid;
    register uint64_t x3 __asm__("x3") = cputype;
    register uint64_t x4 __asm__("x4") = cpusubtype;
    register uint64_t x16 __asm__("x16") = 489; // SYS_mremap_encrypted
    uint64_t failed;
    __asm__ volatile("svc #0x80\n\tcset %[f], cs"
                     : "+r"(x0), "+r"(x1), [f] "=r"(failed)
                     : "r"(x2), "r"(x3), "r"(x4), "r"(x16)
                     : "memory", "cc");
    if (failed) { errno = (int)x0; return -1; }
    return (int)x0;
}

static int do_mremap_encrypted(void *addr, size_t len, uint32_t cryptid,
                               uint32_t cputype, uint32_t cpusubtype) {
    static mremap_encrypted_fn fn;
    static int resolved;
    if (!resolved) {
        fn = (mremap_encrypted_fn)dlsym(RTLD_DEFAULT, "mremap_encrypted");
        resolved = 1;
    }
    if (fn) return fn(addr, len, cryptid, cputype, cpusubtype);
    return raw_mremap_encrypted(addr, len, cryptid, cputype, cpusubtype);
}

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

int fp_attempt(const char *path, const fp_slice_t *s, int mode, bool addsigs,
               uint8_t *out, fp_attempt_t *res) {
    memset(res, 0, sizeof *res);
    res->mode = mode; res->addsigs = addsigs; res->mremap_ret = -1;
    const uint64_t pg = (uint64_t)getpagesize();
    if (!s->has_enc || s->cryptsize == 0) return -1;
    if ((uint64_t)s->cryptoff + s->cryptsize > s->slice_size) { res->mmap_errno = EINVAL; return -1; }
    if (s->slice_off % pg) { res->mmap_errno = EINVAL; return -1; }
    if (s->cryptoff % pg) { res->mremap_errno = EINVAL; return -1; }

    int fd = open(path, O_RDONLY);
    if (fd < 0) { res->mmap_errno = errno; return -1; }

    if (addsigs && s->cs_size) {
        size_t sig_len = (size_t)s->cs_size;
        void *sig = mmap(NULL, sig_len, PROT_READ, MAP_PRIVATE, fd,
                         (off_t)(s->slice_off + s->cs_off));
        if (sig != MAP_FAILED) {
            fsignatures_t fs = { .fs_file_start = (off_t)s->slice_off,
                                 .fs_blob_start = sig,
                                 .fs_blob_size = s->cs_size };
            if (fcntl(fd, F_ADDFILESIGS_RETURN, &fs) == -1) res->sig_errno = errno;
            munmap(sig, sig_len);
        } else {
            res->sig_errno = errno;
        }
    }

    uint64_t map_len = ((uint64_t)s->cryptoff + s->cryptsize + pg - 1) & ~(pg - 1);
    int prot = PROT_READ | (mode == FP_MODE_RX_CID1 ? PROT_EXEC : 0);
    uint8_t *base = mmap(NULL, map_len, prot, MAP_PRIVATE, fd, (off_t)s->slice_off);
    if (base == MAP_FAILED) { res->mmap_errno = errno; close(fd); return -1; }

    uint8_t *orig = mmap(NULL, s->cryptsize, PROT_READ, MAP_PRIVATE, fd,
                         (off_t)(s->slice_off + s->cryptoff));
    if (orig == MAP_FAILED) { munmap(base, map_len); close(fd); res->mmap_errno = EIO; return -1; }

    uint8_t *dec = out;
    bool dec_owned = false;
    if (!dec) { dec = malloc(s->cryptsize); dec_owned = true; }
    if (!dec) {
        munmap(orig, s->cryptsize); munmap(base, map_len); close(fd);
        res->mmap_errno = EIO; return -1;
    }

    uint32_t cid = (mode == FP_MODE_R_CID2) ? 2 : 1;
    errno = 0;
    res->mremap_ret = do_mremap_encrypted(base + s->cryptoff, s->cryptsize, cid,
                                          s->cputype, s->cpusubtype);
    res->mremap_errno = res->mremap_ret == 0 ? 0 : errno;

    if (res->mremap_ret == 0) {
        uint64_t total = (s->cryptsize + pg - 1) / pg;
        res->pages_total = total;
        for (uint64_t i = 0; i < total; i++) {
            uint64_t off = i * pg;
            uint64_t n = (off + pg <= s->cryptsize) ? pg : (s->cryptsize - off);
            vm_size_t got = 0;
            kern_return_t kr = vm_read_overwrite(
                mach_task_self(), (vm_address_t)(base + s->cryptoff + off),
                (vm_size_t)n, (vm_address_t)(dec + off), &got);
            if (kr == KERN_SUCCESS && got == n) {
                res->pages_ok++;
            } else {
                if (!res->first_fail_kr) {
                    res->first_fail_kr = kr ? kr : -1;
                    res->first_fail_off = s->cryptoff + off;
                }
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
    return (res->mremap_ret == 0 && res->pages_ok == res->pages_total && res->changed) ? 0 : -1;
}

static bool attempt_looks_decrypted(const fp_attempt_t *a) {
    if (a->mremap_ret != 0 || a->pages_ok != a->pages_total || !a->changed) return false;
    if (a->ent_after <= 0.001) return false;
    if (a->ent_after < 7.5 && a->ret_after > a->ret_before) return true;
    return a->ent_before > 7.9 && a->ent_after < a->ent_before - 0.25;
}

int fp_decrypt_file(const char *in_path, const char *out_path, fp_log_t log,
                    bool (*should_cancel)(void *), void *ctx) {
    fp_slice_t sl[FP_MAX_SLICES]; int n = 0; char err[256] = {0};
    if (fp_parse(in_path, sl, FP_MAX_SLICES, &n, err, sizeof err) != 0) return -1;
    bool any = false;
    for (int i = 0; i < n; i++) if (sl[i].has_enc && sl[i].cryptid) any = true;
    if (!any) return 1;
    if (strcmp(in_path, out_path) != 0 && copy_file(in_path, out_path) != 0) return -1;

    int out = open(out_path, O_RDWR);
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
        if (!dec) dec = malloc(s->cryptsize);

        bool done = false;
        bool cancelled = false;
        for (size_t k = 0; k < sizeof order / sizeof order[0] && !done; k++) {
            if (should_cancel && should_cancel(ctx)) { cancelled = true; break; }
            fp_attempt_t a;
            fp_attempt(in_path, s, order[k][0], order[k][1], dec, &a);
            done = attempt_looks_decrypted(&a);
        }
        if (cancelled) {
            if (dec_mapped) munmap(dec, s->cryptsize); else free(dec);
            return -2;
        }
        if (!done) {
            if (dec_mapped) munmap(dec, s->cryptsize); else free(dec);
            return -1;
        }
        uint32_t zero = 0;
        bool body_written = dec_mapped ||
            pwrite_full(out, dec, s->cryptsize, (off_t)(s->slice_off + s->cryptoff));
        if (!body_written ||
            !pwrite_full(out, &zero, 4,
                (off_t)(s->enc_lc_off + offsetof(struct encryption_info_command, cryptid)))) {
            rc = -1;
        }
        if (dec_mapped) {
            if (rc == 0 && msync(dec, s->cryptsize, MS_SYNC) != 0) rc = -1;
            munmap(dec, s->cryptsize);
        } else {
            free(dec);
        }
    }
    if (rc == 0 && fsync(out) != 0) rc = -1;
    close(out);
    return rc;
}
"""#

    private static let mainM = #"""
int fp_decrypt_tree(const char *appDir,
                    fp_progress_cb cb,
                    fp_line_cb line,
                    fp_cancel_cb shouldCancel,
                    void *ctx,
                    int *failed,
                    int *skipped,
                    char *err,
                    int errlen) {
    fp_tree_ctx_t tree = { cb, line, shouldCancel, ctx };
    char *paths[2] = { (char *)appDir, NULL };
    FTS *fts = fts_open(paths, FTS_PHYSICAL | FTS_NOCHDIR, NULL);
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
        snprintf(tmp, sizeof tmp, "%s.fpdec", entry->fts_path);
        int r = fp_decrypt_file(entry->fts_path, tmp, tree_log, tree_cancel, &tree);
        if (r == 0) {
            if (rename(tmp, entry->fts_path) == 0) done++;
            else { unlink(tmp); fail++; if (cb) cb(ctx, rel, -1, size); continue; }
            if (cb) cb(ctx, rel, 0, size);
        } else if (r == -2) {
            unlink(tmp); done = -2; break;
        } else {
            unlink(tmp);
            if (r == 1) { skip++; if (cb) cb(ctx, rel, 1, size); }
            else { fail++; if (cb) cb(ctx, rel, -1, size); }
        }
    }
    fts_close(fts);
    if (failed) *failed = fail;
    if (skipped) *skipped = skip;
    return done == -2 ? -2 : done;
}

int fp_exec_memory_available(void) {
    void *p = mmap(NULL, 0x4000, PROT_READ | PROT_WRITE | PROT_EXEC,
                   MAP_PRIVATE | MAP_ANON, -1, 0);
    if (p != MAP_FAILED) { munmap(p, 0x4000); return 1; }
    p = mmap(NULL, 0x4000, PROT_READ | PROT_WRITE | PROT_EXEC,
             MAP_PRIVATE | MAP_ANON | MAP_JIT, -1, 0);
    if (p != MAP_FAILED) { munmap(p, 0x4000); return 1; }
    return 0;
}

int fp_deflate_fd(const char *srcPath, int outFd, int level,
                  uint32_t *crcOut, uint64_t *usizeOut, uint64_t *csizeOut,
                  char *err, int errlen) {
    int ifd = open(srcPath, O_RDONLY);
    uint8_t *in = malloc(FP_DEFLATE_CHUNK);
    uint8_t *out = malloc(FP_DEFLATE_CHUNK);
    z_stream zs; memset(&zs, 0, sizeof zs);
    deflateInit2(&zs, level, Z_DEFLATED, -MAX_WBITS, 8, Z_DEFAULT_STRATEGY);

    uLong checksum = crc32(0, Z_NULL, 0);
    uint64_t usize = 0, csize = 0;
    ssize_t r; int flush = Z_NO_FLUSH;
    do {
        r = read(ifd, in, FP_DEFLATE_CHUNK);
        if (r > 0) { checksum = crc32(checksum, in, (uInt)r); usize += (uint64_t)r; }
        zs.next_in = in;
        zs.avail_in = (uInt)r;
        flush = (r == 0) ? Z_FINISH : Z_NO_FLUSH;
        do {
            zs.next_out = out;
            zs.avail_out = FP_DEFLATE_CHUNK;
            deflate(&zs, flush);
            size_t produced = FP_DEFLATE_CHUNK - zs.avail_out;
            write(outFd, out, produced);
            csize += produced;
        } while (zs.avail_out == 0);
    } while (flush != Z_FINISH);

    *crcOut = (uint32_t)checksum;
    *usizeOut = usize;
    *csizeOut = csize;
    deflateEnd(&zs);
    free(in); free(out); close(ifd);
    return 0;
}
"""#
}
