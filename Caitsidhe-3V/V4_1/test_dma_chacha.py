"""
Testes cocotb para o DMA (MM2S -> ChaCha20 -> S2MM) com memória de 34 bits
(32 de dado + 2 de taint) e política de taint.

Topologia (ver tb_dma_chacha.v):
    memória --AXI4 rd--> [MM2S] --AXIS--> [ChaCha20] --AXIS--> [S2MM] --AXI4 wr--> memória
"""
import random
from collections import deque

import cocotb
from cocotb.clock import Clock
from cocotb.triggers import RisingEdge, ClockCycles

from chacha_ref import chacha20_words

# ----------------------------------------------------------------------------
# Constantes do DUT
# ----------------------------------------------------------------------------
REG_BASE, REG_LEN, REG_DEST, REG_STATUS, REG_START = 0x00, 0x04, 0x08, 0x0C, 0x10
REG_CONFIG, REG_MM2S_TUSER, REG_MM2S_TDEST = 0x14, 0x18, 0x1C
REG_S2MM_LAST_TUSER, REG_S2MM_LAST_TDEST = 0x20, 0x24

ST_MM2S_BUSY, ST_MM2S_DONE = 1 << 0, 1 << 1
ST_S2MM_BUSY, ST_S2MM_DONE = 1 << 2, 1 << 3
ST_MM2S_ERR, ST_S2MM_ERR = 1 << 4, 1 << 5
ST_MM2S_SEC, ST_S2MM_SEC = 1 << 6, 1 << 7

SECURE_BASE = 0x8000_0000
M32 = 0xFFFF_FFFF

DEFAULT_KEY = bytes(range(32))
DEFAULT_NONCE = bytes.fromhex("000000000000004a00000000")


def bit(sig):
    """Lê 1 bit tratando X/Z como 0 (a FIFO vazia expõe X em rd_data)."""
    v = sig.value
    return int(v) if v.is_resolvable else 0


def to_int(sig):
    return int(sig.value)


def words_to_bytes(words):
    return b"".join(w.to_bytes(4, "little") for w in words)


def taint_model(inp, req, auth, match, sink_secure):
    """Modelo Python de taint_policy.v -> (output_taint, stream_allowed, violation)."""
    in_lvl = 2 if (inp >> 1) & 1 else inp & 1
    req_lvl = 2 if (req >> 1) & 1 else req & 1
    downgrade = req_lvl < in_lvl
    valid_decl = bool(auth and match and inp == 0b01 and req == 0b00)
    unauth = downgrade and not valid_decl
    if valid_decl:
        out = req
    elif unauth:
        out = inp
    else:
        out = req if req_lvl > in_lvl else inp
    allowed = (not (inp >> 1) & 1) or bool(sink_secure)
    return out, allowed, unauth or not allowed


# ----------------------------------------------------------------------------
# Modelo de memória AXI4 (34 bits/palavra) com latências aleatórias
# ----------------------------------------------------------------------------
class AxiMemory:
    def __init__(self, dut, rng, stall_prob=0.0, max_latency=0):
        self.dut = dut
        self.rng = rng
        self.stall_prob = stall_prob      # prob. de segurar ready em um ciclo
        self.max_latency = max_latency    # atraso extra (ciclos) para R e B
        self.mem = {}                     # addr(byte) -> palavra de 34 bits
        self.rd_err_addrs = set()         # endereços que respondem SLVERR
        self.wr_err_addrs = set()
        self.rd_log, self.wr_log = [], []  # (addr) lidos / (addr, word) escritos
        self.protocol_errors = []
        self._ar_q, self._r_q = deque(), deque()
        self._aw_q, self._w_q, self._b_q = deque(), deque(), deque()

    # -- acesso direto (backdoor) --
    def load(self, addr, words, taints=None):
        taints = taints or [0] * len(words)
        for i, (w, t) in enumerate(zip(words, taints)):
            self.mem[addr + 4 * i] = ((t & 3) << 32) | (w & M32)

    def dump(self, addr, n):
        """Retorna (dados, taints) de n palavras a partir de addr."""
        ws = [self.mem.get(addr + 4 * i, None) for i in range(n)]
        assert None not in ws, f"palavra não escrita em {hex(addr)}+{ws.index(None)*4}"
        return [w & M32 for w in ws], [(w >> 32) & 3 for w in ws]

    def start(self):
        d = self.dut
        for s in (d.m_axi_mm2s_arready, d.m_axi_mm2s_rvalid, d.m_axi_mm2s_rlast,
                  d.m_axi_s2mm_awready, d.m_axi_s2mm_wready, d.m_axi_s2mm_bvalid):
            s.value = 0
        d.m_axi_mm2s_rdata.value = 0
        d.m_axi_mm2s_rresp.value = 0
        d.m_axi_s2mm_bresp.value = 0
        for c in (self._ar, self._r, self._aw, self._w, self._b):
            cocotb.start_soon(c())

    def _ok(self):
        return self.rng.random() >= self.stall_prob

    def _lat(self):
        return self.rng.randint(0, self.max_latency) if self.max_latency else 0

    # -- leitura --
    async def _ar(self):
        d = self.dut
        while True:
            rdy = self._ok()
            d.m_axi_mm2s_arready.value = int(rdy)
            await RisingEdge(d.clk)
            if rdy and bit(d.m_axi_mm2s_arvalid):
                if to_int(d.m_axi_mm2s_arlen) != 0 or to_int(d.m_axi_mm2s_arsize) != 2 \
                        or to_int(d.m_axi_mm2s_arburst) != 1:
                    self.protocol_errors.append("AR com len/size/burst inesperado")
                addr = to_int(d.m_axi_mm2s_araddr)
                self.rd_log.append(addr)
                self._ar_q.append(addr)

    async def _r(self):
        d = self.dut
        while True:
            if not self._ar_q:
                d.m_axi_mm2s_rvalid.value = 0
                await RisingEdge(d.clk)
                continue
            addr = self._ar_q.popleft()
            for _ in range(self._lat()):
                d.m_axi_mm2s_rvalid.value = 0
                await RisingEdge(d.clk)
            d.m_axi_mm2s_rdata.value = self.mem.get(addr, 0xDEAD_BEEF)
            d.m_axi_mm2s_rresp.value = 0b10 if addr in self.rd_err_addrs else 0
            d.m_axi_mm2s_rlast.value = 1
            d.m_axi_mm2s_rvalid.value = 1
            while True:
                await RisingEdge(d.clk)
                if bit(d.m_axi_mm2s_rready):
                    break
            d.m_axi_mm2s_rvalid.value = 0

    # -- escrita --
    async def _aw(self):
        d = self.dut
        while True:
            rdy = self._ok()
            d.m_axi_s2mm_awready.value = int(rdy)
            await RisingEdge(d.clk)
            if rdy and bit(d.m_axi_s2mm_awvalid):
                if to_int(d.m_axi_s2mm_awlen) != 0 or to_int(d.m_axi_s2mm_awsize) != 2 \
                        or to_int(d.m_axi_s2mm_awburst) != 1:
                    self.protocol_errors.append("AW com len/size/burst inesperado")
                self._aw_q.append(to_int(d.m_axi_s2mm_awaddr))

    async def _w(self):
        d = self.dut
        while True:
            rdy = self._ok()
            d.m_axi_s2mm_wready.value = int(rdy)
            await RisingEdge(d.clk)
            if rdy and bit(d.m_axi_s2mm_wvalid):
                if to_int(d.m_axi_s2mm_wstrb) != 0xF or not bit(d.m_axi_s2mm_wlast):
                    self.protocol_errors.append("W com wstrb!=0xF ou wlast=0")
                self._w_q.append(to_int(d.m_axi_s2mm_wdata))
            while self._aw_q and self._w_q:
                addr, word = self._aw_q.popleft(), self._w_q.popleft()
                self.mem[addr] = word
                self.wr_log.append((addr, word))
                self._b_q.append(0b10 if addr in self.wr_err_addrs else 0)

    async def _b(self):
        d = self.dut
        while True:
            if not self._b_q:
                d.m_axi_s2mm_bvalid.value = 0
                await RisingEdge(d.clk)
                continue
            resp = self._b_q.popleft()
            for _ in range(self._lat()):
                d.m_axi_s2mm_bvalid.value = 0
                await RisingEdge(d.clk)
            d.m_axi_s2mm_bresp.value = resp
            d.m_axi_s2mm_bvalid.value = 1
            while True:
                await RisingEdge(d.clk)
                if bit(d.m_axi_s2mm_bready):
                    break
            d.m_axi_s2mm_bvalid.value = 0


# ----------------------------------------------------------------------------
# Ambiente de teste
# ----------------------------------------------------------------------------
class Env:
    def __init__(self, dut, seed=1, stall_prob=0.0, max_latency=0):
        self.dut = dut
        self.rng = random.Random(seed)
        self.mem = AxiMemory(dut, self.rng, stall_prob, max_latency)
        self.plain_log, self.cipher_log = [], []   # (data, user, dest, last)
        self.viol_seen = False
        self.key, self.nonce, self.counter = DEFAULT_KEY, DEFAULT_NONCE, 0
        self.req_taint = 0
        self.auth = self.match = self.sink_secure = 0

    async def setup(self):
        d = self.dut
        try:
            clk = Clock(d.clk, 10, unit="ns")       # cocotb >= 2.0
        except TypeError:
            clk = Clock(d.clk, 10, units="ns")      # cocotb 1.x
        cocotb.start_soon(clk.start())
        d.rst_n.value = 0
        for s in (d.s_axi_awvalid, d.s_axi_wvalid, d.s_axi_arvalid,
                  d.s_axi_bready, d.s_axi_rready):
            s.value = 0
        for s in (d.s_axi_awaddr, d.s_axi_wdata, d.s_axi_araddr):
            s.value = 0
        d.s_axi_wstrb.value = 0xF
        self.mem.start()
        self.apply_crypto()
        await ClockCycles(d.clk, 5)
        d.rst_n.value = 1
        await ClockCycles(d.clk, 2)
        cocotb.start_soon(self._monitor())

    async def reset(self):
        """Reset do DUT (zera o contador ChaCha interno)."""
        d = self.dut
        d.rst_n.value = 0
        await ClockCycles(d.clk, 3)
        d.rst_n.value = 1
        await ClockCycles(d.clk, 2)
        self.plain_log.clear(); self.cipher_log.clear()

    async def fresh(self):
        """Reset do DUT + limpa memória e logs (para repetir cenários no mesmo teste)."""
        await self.reset()
        self.mem.mem.clear(); self.mem.rd_log.clear(); self.mem.wr_log.clear()
        self.viol_seen = False

    def apply_crypto(self):
        d = self.dut
        d.key.value = int.from_bytes(self.key, "little")
        d.nonce.value = int.from_bytes(self.nonce, "little")
        d.initial_counter.value = self.counter
        d.requested_taint.value = self.req_taint
        d.declassify_authorized.value = self.auth
        d.declassify_match.value = self.match
        d.sink_secure.value = self.sink_secure

    def set_crypto(self, **kw):
        for k, v in kw.items():
            setattr(self, k, v)
        self.apply_crypto()

    async def _monitor(self):
        d = self.dut
        while True:
            await RisingEdge(d.clk)
            if bit(d.plain_tvalid) and bit(d.plain_tready):
                self.plain_log.append((to_int(d.plain_tdata), to_int(d.plain_tuser),
                                       to_int(d.plain_tdest), bit(d.plain_tlast)))
            if bit(d.cipher_tvalid) and bit(d.cipher_tready):
                self.cipher_log.append((to_int(d.cipher_tdata), to_int(d.cipher_tuser),
                                        to_int(d.cipher_tdest), bit(d.cipher_tlast)))
            if bit(d.policy_violation):
                self.viol_seen = True

    # -- AXI4-Lite --
    async def reg_write(self, addr, data):
        d = self.dut
        d.s_axi_awaddr.value = addr; d.s_axi_awvalid.value = 1
        d.s_axi_wdata.value = data;  d.s_axi_wvalid.value = 1
        while True:
            await RisingEdge(d.clk)
            if bit(d.s_axi_awready) and bit(d.s_axi_wready):
                break
        d.s_axi_awvalid.value = 0; d.s_axi_wvalid.value = 0
        d.s_axi_bready.value = 1
        while True:
            await RisingEdge(d.clk)
            if bit(d.s_axi_bvalid):
                resp = to_int(d.s_axi_bresp)
                break
        d.s_axi_bready.value = 0
        assert resp == 0, f"BRESP={resp} na escrita em {hex(addr)}"

    async def reg_read(self, addr):
        d = self.dut
        d.s_axi_araddr.value = addr; d.s_axi_arvalid.value = 1
        while True:
            await RisingEdge(d.clk)
            if bit(d.s_axi_arready):
                break
        d.s_axi_arvalid.value = 0
        d.s_axi_rready.value = 1
        while True:
            await RisingEdge(d.clk)
            if bit(d.s_axi_rvalid):
                val = to_int(d.s_axi_rdata)
                break
        d.s_axi_rready.value = 0
        return val

    # -- DMA --
    async def program(self, src, dst, n, tdest=0):
        await self.reg_write(REG_BASE, src)
        await self.reg_write(REG_LEN, n)
        await self.reg_write(REG_DEST, dst)
        await self.reg_write(REG_MM2S_TDEST, tdest)

    async def start(self):
        await self.reg_write(REG_START, 1)

    async def wait_done(self, timeout_cycles=20000):
        """Espera mm2s_done e s2mm_done (sticky). Retorna o STATUS final."""
        for _ in range(timeout_cycles // 4):
            st = await self.reg_read(REG_STATUS)
            if (st & ST_MM2S_DONE) and (st & ST_S2MM_DONE):
                return st
            await ClockCycles(self.dut.clk, 2)
        raise AssertionError(f"timeout aguardando DMA; STATUS={hex(st)}")

    async def run(self, src, dst, n, tdest=0, timeout_cycles=20000):
        await self.program(src, dst, n, tdest)
        await self.start()
        st = await self.wait_done(timeout_cycles)
        await ClockCycles(self.dut.clk, 3)
        return st

    # -- verificação --
    def expected(self, plain, taints):
        """Cifra esperada + taint esperado por palavra (com a política atual)."""
        ct = chacha20_words(self.key, self.nonce, self.counter, plain)
        tt = [taint_model(t, self.req_taint, self.auth, self.match, self.sink_secure)[0]
              for t in taints]
        return ct, tt

    def check_no_protocol_errors(self):
        assert not self.mem.protocol_errors, self.mem.protocol_errors


def rand_words(rng, n):
    return [rng.getrandbits(32) for _ in range(n)]


async def new_env(dut, **kw):
    env = Env(dut, **kw)
    await env.setup()
    return env


# ============================================================================
# TESTES
# ============================================================================
@cocotb.test()
async def test_reset_and_registers(dut):
    """Valores de reset, R/W dos registradores e registradores somente leitura."""
    env = await new_env(dut)
    for reg in (REG_BASE, REG_LEN, REG_DEST, REG_STATUS, REG_CONFIG, REG_MM2S_TUSER,
                REG_MM2S_TDEST, REG_S2MM_LAST_TUSER, REG_S2MM_LAST_TDEST):
        assert await env.reg_read(reg) == 0, f"reg {hex(reg)} deveria ser 0 após reset"

    for reg, val in ((REG_BASE, 0x1234_5678), (REG_LEN, 77), (REG_DEST, 0x0000_ABC0),
                     (REG_CONFIG, 0xA5A5_A5A5), (REG_MM2S_TDEST, 0xB)):
        await env.reg_write(reg, val)
        assert await env.reg_read(reg) == val, f"readback do reg {hex(reg)}"

    # STATUS / LAST_* são somente leitura
    await env.reg_write(REG_STATUS, M32)
    assert await env.reg_read(REG_STATUS) == 0
    await env.reg_write(REG_S2MM_LAST_TUSER, M32)
    assert await env.reg_read(REG_S2MM_LAST_TUSER) == 0
    # START sempre lê 0
    assert await env.reg_read(REG_START) == 0


@cocotb.test()
async def test_basic_encrypt(dut):
    """1 bloco (16 palavras), contador 0: memória destino = ChaCha20(plaintext)."""
    env = await new_env(dut, seed=11)
    plain = rand_words(env.rng, 16)
    env.mem.load(0x100, plain)
    st = await env.run(0x100, 0x400, 16)

    assert not st & (ST_MM2S_ERR | ST_S2MM_ERR | ST_MM2S_SEC | ST_S2MM_SEC), hex(st)
    ct, tt = env.expected(plain, [0] * 16)
    got, gt = env.mem.dump(0x400, 16)
    assert got == ct, "ciphertext difere da referência"
    assert gt == tt
    assert got != plain
    # origem intacta, exatamente 16 leituras e 16 escritas, endereços sequenciais
    assert env.mem.dump(0x100, 16)[0] == plain
    assert env.mem.rd_log == [0x100 + 4 * i for i in range(16)]
    assert [a for a, _ in env.mem.wr_log] == [0x400 + 4 * i for i in range(16)]
    env.check_no_protocol_errors()


@cocotb.test()
async def test_multi_block(dut):
    """Várias palavras atravessando fronteiras de bloco de 64 bytes (contador inicial 0)."""
    env = await new_env(dut, seed=100)
    for n in (1, 5, 15, 16, 17, 32, 33, 50):
        await env.fresh()
        plain = rand_words(env.rng, n)
        env.mem.load(0x200, plain)
        await env.run(0x200, 0x2000, n)
        ct, _ = env.expected(plain, [0] * n)
        got, _ = env.mem.dump(0x2000, n)
        assert got == ct, f"n={n}: ciphertext difere"
    env.check_no_protocol_errors()


@cocotb.test()
async def test_rfc8439_vector(dut):
    """RFC 8439 §2.4.2: chave 00..1f, nonce 0..4a.., contador inicial 1, 114 bytes."""
    pt = (b"Ladies and Gentlemen of the class of '99: If I could offer you "
          b"only one tip for the future, sunscreen would be it.")
    assert len(pt) == 114
    pt_padded = pt + b"\x00" * (-len(pt) % 4)
    plain = [int.from_bytes(pt_padded[i:i + 4], "little") for i in range(0, len(pt_padded), 4)]

    env = await new_env(dut, seed=5)
    env.set_crypto(counter=1)
    env.mem.load(0x0, plain)
    await env.run(0x0, 0x1000, len(plain))
    got, _ = env.mem.dump(0x1000, len(plain))
    ct_bytes = words_to_bytes(got)[:114]

    # primeiros 16 bytes do ciphertext publicados na RFC
    assert ct_bytes[:16] == bytes.fromhex("6e2e359a2568f98041ba0728dd0d6981"), \
        "primeiro bloco não bate com o vetor da RFC 8439"
    # e a referência Python completa (2 blocos: contadores 1 e 2)
    assert got == chacha20_words(DEFAULT_KEY, DEFAULT_NONCE, 1, plain), \
        "2º bloco não usou contador inicial+1 (ver initial_counter no wrapper)"


@cocotb.test()
async def test_nonzero_initial_counter_multiblock(dut):
    """Contador inicial arbitrário com mais de 1 bloco: bloco k deve usar counter+k."""
    env = await new_env(dut, seed=6)
    env.set_crypto(counter=0x1234)
    n = 40
    plain = rand_words(env.rng, n)
    env.mem.load(0x0, plain)
    await env.run(0x0, 0x800, n)
    got, _ = env.mem.dump(0x800, n)
    assert got == chacha20_words(env.key, env.nonce, 0x1234, plain)


@cocotb.test()
async def test_decrypt_roundtrip(dut):
    """Cifra e depois decifra passando o ciphertext de volta pelo DMA (após reset)."""
    env = await new_env(dut, seed=7)
    n = 37
    plain = rand_words(env.rng, n)
    env.mem.load(0x0, plain)
    await env.run(0x0, 0x1000, n)
    ct, _ = env.mem.dump(0x1000, n)
    assert ct != plain

    await env.reset()           # zera o contador de blocos interno
    await env.run(0x1000, 0x2000, n)
    back, _ = env.mem.dump(0x2000, n)
    assert back == plain, "decifrar(cifrar(x)) != x"


@cocotb.test()
async def test_stream_sideband(dut):
    """TLAST só no último beat, TDEST = MM2S_TDEST, TUSER = taint da memória, ordem preservada."""
    env = await new_env(dut, seed=8)
    n = 20
    plain = rand_words(env.rng, n)
    taints = [env.rng.choice([0, 1]) for _ in range(n)]
    env.mem.load(0x0, plain, taints)
    await env.run(0x0, 0x1000, n, tdest=0xA)

    assert len(env.plain_log) == n and len(env.cipher_log) == n
    for i, (dat, usr, dst, last) in enumerate(env.plain_log):
        assert dat == plain[i] and usr == taints[i] and dst == 0xA, f"plain beat {i}"
        assert last == int(i == n - 1), f"plain tlast beat {i}"
    ct, tt = env.expected(plain, taints)
    for i, (dat, usr, dst, last) in enumerate(env.cipher_log):
        assert dat == ct[i] and usr == tt[i] and dst == 0xA, f"cipher beat {i}"
        assert last == int(i == n - 1), f"cipher tlast beat {i}"
    # os registradores de debug refletem o último beat que chegou no S2MM
    assert await env.reg_read(REG_S2MM_LAST_TDEST) == 0xA
    assert await env.reg_read(REG_S2MM_LAST_TUSER) == tt[-1]


@cocotb.test()
async def test_taint_propagation(dut):
    """Taint por palavra é preservado até o destino; policy_violation segue o modelo da política.

    Obs.: com requested_taint=00, toda palavra 01 conta como "downgrade não autorizado"
    (taint mantido, mas policy_violation sobe). Com requested_taint=01 não há violação.
    """
    env = await new_env(dut, seed=9)
    n = 24
    plain = rand_words(env.rng, n)
    taints = [i % 2 for i in range(n)]              # 00/01 alternados
    for req in (0b00, 0b01):
        await env.fresh()
        env.set_crypto(req_taint=req)
        env.mem.load(0x0, plain, taints)
        await env.run(0x0, 0x1000, n)
        got, gt = env.mem.dump(0x1000, n)
        _, exp_t = env.expected(plain, taints)
        assert gt == exp_t, f"req={req}"
        if req == 0b00:
            assert gt == taints                     # nada é rebaixado
        exp_viol = any(taint_model(t, req, 0, 0, 0)[2] for t in taints)
        assert env.viol_seen == exp_viol, f"req={req}: policy_violation={env.viol_seen}, esperado {exp_viol}"


@cocotb.test()
async def test_taint_upgrade(dut):
    """requested_taint=01 eleva palavras públicas (00) para confidenciais (01)."""
    env = await new_env(dut, seed=10)
    env.set_crypto(req_taint=0b01)
    n = 8
    plain = rand_words(env.rng, n)
    env.mem.load(0x0, plain, [0] * n)
    await env.run(0x0, 0x1000, n)
    _, gt = env.mem.dump(0x1000, n)
    assert gt == [0b01] * n
    assert not env.viol_seen


@cocotb.test()
async def test_declassification(dut):
    """01 -> 00 só passa com authorized && match; sem isso o taint é mantido e há violação."""
    n = 8
    # (a) autorizado + match: rebaixa para 00, sem violação
    env = await new_env(dut, seed=12)
    env.set_crypto(req_taint=0b00, auth=1, match=1)
    plain = rand_words(env.rng, n)
    env.mem.load(0x0, plain, [0b01] * n)
    await env.run(0x0, 0x1000, n)
    got, gt = env.mem.dump(0x1000, n)
    assert gt == [0b00] * n, "declassificação autorizada deveria zerar o taint"
    assert got == chacha20_words(env.key, env.nonce, 0, plain)
    assert not env.viol_seen

    # (b) sem autorização: taint permanece 01 e policy_violation é sinalizado
    await env.fresh()
    env.set_crypto(req_taint=0b00, auth=0, match=1)
    env.mem.load(0x0, plain, [0b01] * n)
    await env.run(0x0, 0x1000, n)
    _, gt = env.mem.dump(0x1000, n)
    assert gt == [0b01] * n, "downgrade não autorizado não pode reduzir o taint"
    assert env.viol_seen, "policy_violation deveria ter sido levantado"

    # (c) autorizado mas sem match
    await env.fresh()
    env.set_crypto(req_taint=0b00, auth=1, match=0)
    env.mem.load(0x0, plain, [0b01] * n)
    await env.run(0x0, 0x1000, n)
    _, gt = env.mem.dump(0x1000, n)
    assert gt == [0b01] * n


@cocotb.test()
async def test_isolated_blocked_until_sink_secure(dut):
    """Palavra isolada (taint 1x) trava o stream enquanto sink_secure=0; libera com sink_secure=1."""
    env = await new_env(dut, seed=13)
    n = 6
    plain = rand_words(env.rng, n)
    taints = [0, 0, 0b10, 0, 0, 0]
    env.mem.load(0x0, plain, taints)

    env.set_crypto(sink_secure=0)
    await env.program(0x0, 0x1000, n)
    await env.start()
    await ClockCycles(dut.clk, 300)
    st = await env.reg_read(REG_STATUS)
    assert not (st & ST_S2MM_DONE), "não deveria concluir com palavra isolada e sink inseguro"
    assert st & ST_MM2S_BUSY or st & ST_S2MM_BUSY
    assert env.viol_seen, "policy_violation deveria sinalizar o bloqueio"
    assert len(env.cipher_log) == 2, "só as 2 palavras antes da isolada devem passar"

    env.set_crypto(sink_secure=1)
    await env.wait_done()
    await ClockCycles(dut.clk, 3)
    got, gt = env.mem.dump(0x1000, n)
    assert gt == taints                      # taint 10 preservado no destino
    assert got == chacha20_words(env.key, env.nonce, 0, plain)


@cocotb.test()
async def test_backpressure_random_latency(dut):
    """Memória lenta com ready/valid intermitentes e FIFO pequena: dados íntegros."""
    env = await new_env(dut, seed=21, stall_prob=0.5, max_latency=6)
    for seed in (21, 22, 23):
        await env.fresh()
        env.rng.seed(seed)
        n = 100
        plain = rand_words(env.rng, n)
        taints = [env.rng.choice([0, 1]) for _ in range(n)]
        env.mem.load(0x0, plain, taints)
        await env.run(0x0, 0x4000, n, timeout_cycles=200000)
        got, gt = env.mem.dump(0x4000, n)
        ct, tt = env.expected(plain, taints)
        assert got == ct and gt == tt, f"seed {seed}"
    env.check_no_protocol_errors()


@cocotb.test()
async def test_zero_length(dut):
    """LENGTH=0: conclui sem acessos à memória."""
    env = await new_env(dut, seed=30)
    st = await env.run(0x0, 0x1000, 0)
    assert not st & (ST_MM2S_ERR | ST_S2MM_ERR | ST_MM2S_SEC | ST_S2MM_SEC)
    assert env.mem.rd_log == [] and env.mem.wr_log == []


@cocotb.test()
async def test_status_busy_and_sticky_done(dut):
    """busy sobe durante a transferência; done é sticky e cai no próximo start."""
    env = await new_env(dut, seed=31, stall_prob=0.3, max_latency=3)
    n = 20
    env.mem.load(0x0, rand_words(env.rng, n))
    await env.program(0x0, 0x1000, n)
    await env.start()
    st = await env.reg_read(REG_STATUS)
    assert st & (ST_MM2S_BUSY | ST_S2MM_BUSY), "busy deveria estar ativo logo após start"
    assert not st & (ST_MM2S_DONE | ST_S2MM_DONE)
    st = await env.wait_done()
    await ClockCycles(dut.clk, 5)
    st = await env.reg_read(REG_STATUS)
    assert st & ST_MM2S_DONE and st & ST_S2MM_DONE and not st & (ST_MM2S_BUSY | ST_S2MM_BUSY)
    await ClockCycles(dut.clk, 20)
    assert (await env.reg_read(REG_STATUS)) == st, "done deveria ser sticky"
    await env.start()
    st2 = await env.reg_read(REG_STATUS)
    assert not st2 & (ST_MM2S_DONE | ST_S2MM_DONE), "done deve limpar no novo start"
    await env.wait_done()


@cocotb.test()
async def test_security_region_checks(dut):
    """Cross-region e ranges que cruzam SECURE_BASE são bloqueados (bits 6/7 do STATUS)."""
    env = await new_env(dut, seed=40)
    env.mem.load(0x100, rand_words(env.rng, 8))

    # público -> seguro
    await env.program(0x100, SECURE_BASE + 0x100, 8)
    await env.start()
    await ClockCycles(dut.clk, 40)
    st = await env.reg_read(REG_STATUS)
    assert st & ST_MM2S_SEC and st & ST_S2MM_SEC, f"esperava erro de segurança, STATUS={hex(st)}"
    assert not st & (ST_MM2S_BUSY | ST_S2MM_BUSY)
    assert env.mem.rd_log == [] and env.mem.wr_log == [], "nenhum acesso AXI deve ocorrer"

    # range MM2S que atravessa a fronteira segura
    await env.program(SECURE_BASE - 8, 0x200, 8)
    await env.start()
    await ClockCycles(dut.clk, 40)
    st = await env.reg_read(REG_STATUS)
    assert st & ST_MM2S_SEC
    assert env.mem.rd_log == []

    # seguro -> público
    await env.program(SECURE_BASE, 0x300, 4)
    await env.start()
    await ClockCycles(dut.clk, 40)
    assert (await env.reg_read(REG_STATUS)) & (ST_MM2S_SEC | ST_S2MM_SEC)
    assert env.mem.rd_log == []


@cocotb.test()
async def test_secure_to_secure_ok(dut):
    """Transferência inteiramente na região segura é permitida e cifrada corretamente."""
    env = await new_env(dut, seed=41)
    n = 12
    plain = rand_words(env.rng, n)
    env.mem.load(SECURE_BASE + 0x40, plain, [0b01] * n)
    st = await env.run(SECURE_BASE + 0x40, SECURE_BASE + 0x1000, n)
    assert not st & (ST_MM2S_SEC | ST_S2MM_SEC | ST_MM2S_ERR | ST_S2MM_ERR)
    got, gt = env.mem.dump(SECURE_BASE + 0x1000, n)
    assert got == chacha20_words(env.key, env.nonce, 0, plain) and gt == [1] * n


@cocotb.test()
async def test_axi_error_responses(dut):
    """RRESP/BRESP != OKAY viram mm2s_error / s2mm_error no STATUS."""
    env = await new_env(dut, seed=50)
    n = 6
    env.mem.load(0x0, rand_words(env.rng, n))
    env.mem.rd_err_addrs.add(0x8)
    st = await env.run(0x0, 0x1000, n)
    assert st & ST_MM2S_ERR and not st & ST_S2MM_ERR, hex(st)

    await env.reset()
    env.mem.rd_err_addrs.clear()
    env.mem.wr_err_addrs.add(0x1004)
    st = await env.run(0x0, 0x1000, n)
    assert st & ST_S2MM_ERR and not st & ST_MM2S_ERR, hex(st)


@cocotb.test()
async def test_random_regression(dut):
    """Regressão aleatória: chave/nonce/contador/tamanho/taints/latências aleatórios."""
    env = await new_env(dut, seed=999, stall_prob=0.2, max_latency=3)
    for it in range(12):
        await env.fresh()
        env.set_crypto(key=bytes(env.rng.getrandbits(8) for _ in range(32)),
                       nonce=bytes(env.rng.getrandbits(8) for _ in range(12)),
                       counter=env.rng.choice([0, 0, 0, 1, 7, 0xFFFF_FFF0]),
                       req_taint=env.rng.choice([0, 0, 1]))
        n = env.rng.randint(1, 70)
        src = env.rng.randrange(0, 0x1000, 4)
        dst = 0x10000 + env.rng.randrange(0, 0x1000, 4)
        tdest = env.rng.randrange(16)
        plain = rand_words(env.rng, n)
        taints = [env.rng.choice([0, 1]) for _ in range(n)]
        env.mem.load(src, plain, taints)
        await env.run(src, dst, n, tdest=tdest, timeout_cycles=100000)
        got, gt = env.mem.dump(dst, n)
        ct, tt = env.expected(plain, taints)
        assert got == ct, f"iter {it}: n={n} counter={env.counter:#x}"
        assert gt == tt, f"iter {it}: taint"
    env.check_no_protocol_errors()