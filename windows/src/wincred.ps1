# Lê uma credencial genérica do Gerenciador de Credenciais do Windows e escreve o conteúdo no stdout.
# Uso: wincred.ps1 <alvo>   (ex.: gemini:antigravity)
param([Parameter(Mandatory = $true)][string]$Target)
$ErrorActionPreference = 'Stop'
Add-Type -TypeDefinition @'
using System;
using System.Runtime.InteropServices;
using System.Text;
public static class WinCred {
  [StructLayout(LayoutKind.Sequential, CharSet = CharSet.Unicode)]
  struct CREDENTIAL {
    public int Flags; public int Type; public string TargetName; public string Comment;
    public long LastWritten; public int CredentialBlobSize; public IntPtr CredentialBlob;
    public int Persist; public int AttributeCount; public IntPtr Attributes; public string TargetAlias; public string UserName;
  }
  [DllImport("advapi32.dll", CharSet = CharSet.Unicode, SetLastError = true)]
  static extern bool CredRead(string target, int type, int flags, out IntPtr cred);
  [DllImport("advapi32.dll")] static extern void CredFree(IntPtr cred);
  public static string Read(string target) {
    IntPtr p;
    if (!CredRead(target, 1, 0, out p)) return null;
    try {
      var c = (CREDENTIAL)Marshal.PtrToStructure(p, typeof(CREDENTIAL));
      var bytes = new byte[c.CredentialBlobSize];
      Marshal.Copy(c.CredentialBlob, bytes, 0, bytes.Length);
      // O conteúdo pode ter sido gravado como UTF-8 ou UTF-16; JSON começa com '{'.
      if (bytes.Length > 1 && bytes[1] == 0) return Encoding.Unicode.GetString(bytes);
      return Encoding.UTF8.GetString(bytes);
    } finally { CredFree(p); }
  }
}
'@
$v = [WinCred]::Read($Target)
if ($null -eq $v) { exit 2 }
[Console]::Out.Write($v)
