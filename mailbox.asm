; mailbox - print a single mailbox count line from ~/.mail with
; per-mailbox SGR colour. Usage:  mailbox <letter>
; e.g. mailbox G  →  ANSI-coloured "G:N\n"
; If the value is 0 the colour switches to dim grey instead.
;
; ~/.mail is a flat text file (one mailbox per line) maintained by
; the user's gmail_fetch script; this program does NOT do any IMAP.
;
; Build: nasm -f elf64 mailbox.asm -o mailbox.o && ld mailbox.o -o mailbox

%define SYS_READ   0
%define SYS_WRITE  1
%define SYS_OPEN   2
%define SYS_CLOSE  3
%define SYS_EXIT   60

section .data
mail_sfx:  db "/.mail", 0
lock_sfx:  db "/.mail.lock", 0
dot_str:   db "."
dot_len    equ $ - dot_str
sp_str:    db " "
sp_len     equ $ - sp_str

; 24-bit RGB SGR escapes — exact match to user's conky palette.
;   G #fbbd8f → 251;189;143
;   A #8fa7fb → 143;167;251
;   P #ce8ffb → 206;143;251
;   D #51c1b7 →  81;193;183
;   dim       → 153;153;153
sgr_G:   db 27, "[38;2;251;189;143m"
sgr_G_len equ $ - sgr_G
sgr_A:   db 27, "[38;2;143;167;251m"
sgr_A_len equ $ - sgr_A
sgr_P:   db 27, "[38;2;206;143;251m"
sgr_P_len equ $ - sgr_P
sgr_D:   db 27, "[38;2;81;193;183m"
sgr_D_len equ $ - sgr_D
sgr_dim: db 27, "[38;2;153;153;153m"
sgr_dim_len equ $ - sgr_dim
sgr_reset: db 27, "[0m", 10
sgr_reset_len equ $ - sgr_reset

section .bss
buf:        resb 256
mail_path:  resb 300                 ; $HOME/.mail
lock_path:  resb 300                 ; $HOME/.mail.lock

section .text
%include "home.inc"
global _start
_start:
    mov rcx, [rsp]
    lea rsi, [rsp + rcx*8 + 16]          ; envp
    lea rdi, [mail_path]
    lea rdx, [mail_sfx]
    call home_join
    lea rdi, [lock_path]
    lea rdx, [lock_sfx]
    call home_join
    ; argv[0] = [rsp+8] (after argc); the letter is argv[1] = [rsp+16].
    mov rdi, [rsp]
    cmp rdi, 2
    jl .die
    mov rdi, [rsp + 16]
    mov al, [rdi]
    test al, al
    jz .die
    mov bl, al                           ; rbx low byte = letter (callee-saved)

    ; Optional argv[2] = "--dot": prepend "." if ~/.mail.lock exists,
    ; else " " (always one char so the segment width stays constant).
    cmp qword [rsp], 3
    jl .no_dot
    mov rsi, [rsp + 24]
    cmp byte [rsi + 0], '-'
    jne .no_dot
    cmp byte [rsi + 1], '-'
    jne .no_dot
    cmp byte [rsi + 2], 'd'
    jne .no_dot
    cmp byte [rsi + 3], 'o'
    jne .no_dot
    cmp byte [rsi + 4], 't'
    jne .no_dot
    ; Try to open lock_path; presence = mail_fetch is running.
    push rbx
    mov rax, SYS_OPEN
    lea rdi, [lock_path]
    xor esi, esi
    xor edx, edx
    syscall
    test rax, rax
    js .dot_off
    mov rdi, rax
    mov rax, SYS_CLOSE
    syscall
    mov rax, SYS_WRITE
    mov rdi, 1
    lea rsi, [dot_str]
    mov rdx, dot_len
    syscall
    pop rbx
    jmp .no_dot
.dot_off:
    mov rax, SYS_WRITE
    mov rdi, 1
    lea rsi, [sp_str]
    mov rdx, sp_len
    syscall
    pop rbx
.no_dot:

    ; Open + read ~/.mail.
    mov rax, SYS_OPEN
    lea rdi, [mail_path]
    xor esi, esi
    xor edx, edx
    syscall
    test rax, rax
    js .die
    mov r12, rax
    mov rax, SYS_READ
    mov rdi, r12
    lea rsi, [buf]
    mov rdx, 256
    syscall
    mov r13, rax                         ; bytes read
    mov rax, SYS_CLOSE
    mov rdi, r12
    syscall
    test r13, r13
    jle .die

    ; Walk lines; find one starting with bl. r14 = line start index.
    xor r14d, r14d
.scan:
    cmp r14d, r13d
    jge .die
    cmp [buf + r14], bl
    je .found
.skip_to_lf:
    cmp r14d, r13d
    jge .die
    cmp byte [buf + r14], 10
    je .past_lf
    inc r14d
    jmp .skip_to_lf
.past_lf:
    inc r14d
    jmp .scan

.found:
    ; Find LF (or end). r15 = end index (exclusive).
    mov r15d, r14d
.find_end:
    cmp r15d, r13d
    jge .have_end
    cmp byte [buf + r15], 10
    je .have_end
    inc r15d
    jmp .find_end
.have_end:

    ; Parse value (digits after "X:").
    mov edx, r14d
    inc edx                              ; past letter
    cmp edx, r15d
    jge .die
    cmp byte [buf + rdx], ':'
    jne .die
    inc edx
    xor r8d, r8d
.peek_val:
    cmp edx, r15d
    jge .have_val
    movzx r9, byte [buf + rdx]
    cmp r9b, '0'
    jb .have_val
    cmp r9b, '9'
    ja .have_val
    sub r9b, '0'
    imul r8d, r8d, 10
    add r8d, r9d
    inc edx
    jmp .peek_val
.have_val:
    ; Pick colour: dim if value is 0, otherwise by letter.
    test r8d, r8d
    jz .colour_dim
    cmp bl, 'G'
    je .clr_G
    cmp bl, 'A'
    je .clr_A
    cmp bl, 'P'
    je .clr_P
    cmp bl, 'D'
    je .clr_D
    ; r12 = ptr to escape, rbp = length
.colour_dim:
    lea r12, [sgr_dim]
    mov ebp, sgr_dim_len
    jmp .colour_set
.clr_G:
    lea r12, [sgr_G]
    mov ebp, sgr_G_len
    jmp .colour_set
.clr_A:
    lea r12, [sgr_A]
    mov ebp, sgr_A_len
    jmp .colour_set
.clr_P:
    lea r12, [sgr_P]
    mov ebp, sgr_P_len
    jmp .colour_set
.clr_D:
    lea r12, [sgr_D]
    mov ebp, sgr_D_len
.colour_set:

    ; Write SGR colour escape (variable length).
    mov rax, SYS_WRITE
    mov rdi, 1
    mov rsi, r12
    mov edx, ebp
    syscall

    ; Write line content [buf + r14 .. buf + r15).
    mov edx, r15d
    sub edx, r14d                        ; length
    mov rax, SYS_WRITE
    mov rdi, 1
    lea rsi, [buf]
    add rsi, r14
    syscall

    ; Write reset + LF.
    mov rax, SYS_WRITE
    mov rdi, 1
    lea rsi, [sgr_reset]
    mov rdx, sgr_reset_len
    syscall

.die:
    mov rax, SYS_EXIT
    xor edi, edi
    syscall
