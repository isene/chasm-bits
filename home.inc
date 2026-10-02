; home.inc — a path under the user's home, for asmites that read a dotfile.
;
; At _start, before the stack moves:
;     mov rcx, [rsp]
;     lea rsi, [rsp + rcx*8 + 16]      ; envp sits after argv and its NULL
;     lea rdi, [path_buf]              ; 300 bytes
;     lea rdx, [suffix]                ; "/.mail", 0
;     call home_join
;
; home_join — rdi = dest, rsi = envp, rdx = suffix. dest = $HOME + suffix.
; No HOME gives the bare suffix, which no open will find. Keeps rsi, so a
; second call can reuse it. Clobbers rax, rcx, rdx, r8.
home_join:
    push rdi
    push rsi
.hj_env:
    mov rax, [rsi]
    test rax, rax
    jz .hj_sfx
    cmp dword [rax], "HOME"
    jne .hj_next
    cmp byte [rax + 4], "="
    je .hj_copy
.hj_next:
    add rsi, 8
    jmp .hj_env
.hj_copy:
    add rax, 5
    mov ecx, 255
.hj_c:
    mov r8b, [rax]
    test r8b, r8b
    jz .hj_sfx
    mov [rdi], r8b
    inc rax
    inc rdi
    dec ecx
    jnz .hj_c
.hj_sfx:
    mov r8b, [rdx]
    mov [rdi], r8b
    inc rdx
    inc rdi
    test r8b, r8b
    jnz .hj_sfx
    pop rsi
    pop rdi
    ret
