# Caitsithe — roteiro de integração e demonstração

CAITSITHE significa **Controlled Access and Integrity for Tagged Streams in Trusted Hardware Engines**: acesso controlado e integridade para fluxos etiquetados em mecanismos de hardware confiáveis.

## Arquitetura atual

O comando identifica um objeto. O núcleo consulta o índice confiável, bloqueia a origem, verifica SHA-256 e HMAC do objeto, aplica política, lê o payload com classificação por etiquetas, cifra com ChaCha20-Poly1305 e publica o resultado no staging somente após commit.

O top integrado é `rtl/control/caitsithe_top.sv`. Seu núcleo interno é `caitsithe_export_core`. A interface de comando é `caitsithe_axi_lite`, apoiada por `caitsithe_mmio`. A ligação desses módulos existe no testbench `tb_caitsithe_axi_export`; ainda falta o wrapper do sistema com o processador AMD.

O cenário `rv32_export` usa uma CPU educacional que executa um subconjunto RV32. Ela não é o IP MicroBlaze V e não executa a aplicação C do Vitis.

## Sequência de integração MicroBlaze V

1. Confirmar a instalação do Vivado/Vitis e a disponibilidade de um part e do IP MicroBlaze V.
2. Repetir os testes `axi_lite`, `axi_export` e `tagged_export` no XSim. Os scripts estão descritos no README.
3. Criar um Block Design com MicroBlaze V de 32 bits, BRAM local para programa/dados/pilha, interface AXI de periféricos e clock/reset. Uma configuração inicial de 64 KB e caches desabilitados facilita a inspeção.
4. Criar um wrapper do `caitsithe_axi_lite` com o `caitsithe_top`, inferir ou empacotar sua interface AXI4-Lite e ligá-la à interconexão do processador. Começar pela base `0x40000000` e conferir o span e a decodificação.
5. Fornecer memória privada do objeto, chaves, índice, etiquetas e autoridade pelo testbench. As portas simplificadas `verify_*` não formam um mestre AXI completo e exigem modelo de memória ou adaptação de protocolo. Não mapear o domínio privado na memória acessível pela CPU.
6. Respeitar READY/VALID no provisionamento, aguardar o scrub e só depois liberar o processador.
7. Validar o BD, gerar seus produtos e wrapper e exportar XSA para a plataforma standalone do Vitis.
8. Adicionar `caitsithe.c`, `caitsithe_mb_v.c`, seus headers e `demo_main.c` à aplicação. Não adicionar `test_caitsithe.c` ao firmware. Conferir a base do periférico e a memória do linker.
9. Compilar para o MicroBlaze V RISC-V real da plataforma e associar o ELF ao processador para simulação, inicializando a BRAM.
10. Simular o sistema e observar as instruções e transações AXI. Um monitor confiável deve comparar ciphertext, tag e nonce; o programa só vê status e comprimento. As variáveis globais do exemplo C ficam em memória, não são portas RTL nem saída automática de console.

Para o fixture: ID `0x1024`, operação `2`, destino `0x3000`, status final `1`, comprimento `8`. A aplicação deve tratar erro/rejeição antes de aceitar done. A biblioteca já aplica essa precedência.

## Limites preservados

- A API da CPU não dá acesso a chaves, plaintext ou bytes do resultado. `result_addr=0x3000` é metadado autorizado, não prova de escrita em RAM de sistema nesse endereço.
- O caminho é limitado pelo buffer (256 bytes por padrão), um banco publicado e um job por vez. O banco exige limpeza privilegiada e scrub antes de nova exportação.
- O polling limitado em C não aborta um acesso AXI bloqueado. SLVERR pode causar exceção no processador; o adaptador C não captura essas exceções automaticamente.
- O cofre é didático e o contador de nonce é volátil. Repetir chave e semente após reset pode repetir nonce. As chaves e sementes dos fixtures são públicas e servem à reprodução dos testes.
- O caminho integrado usa AAD vazio. Um protocolo que exija autenticar metadados do resultado precisa definir seu uso como AAD.
- A proteção depende do isolamento físico das portas e memórias e de todos os escritores relevantes passarem pelo controle. Não há certificação de segurança nem firewall AXI completo do sistema.

## Apresentação

Mostrar o fluxo por ID, os canais AXI, o bloqueio da origem, a publicação após commit e a comparação com o vetor de referência. Mostrar também etiqueta incompatível, rota proibida e adulteração do payload. Só atribuir a execução ao MicroBlaze V após observar o ELF do processador AMD produzindo os acessos AXI no mesmo sistema simulado.

Sinais úteis: `cmd_valid`, `cmd_ready`, `cmd_object_id`, `lock_active`, `busy`, `job_done`, `job_error`, `job_rejected`, `result_published` e `result_length`.

Referências: [AMD UG1711](https://docs.amd.com/r/en-US/ug1711-microblaze-v-embedded-design/Designing-with-the-MicroBlaze-V-Processor), [AMD UG1629](https://docs.amd.com/r/en-US/ug1629-microblaze-v-user-guide/Introduction) e [associação do ELF](https://docs.amd.com/r/en-US/ug994-vivado-ip-subsystems/Adding-an-ELF-File).
