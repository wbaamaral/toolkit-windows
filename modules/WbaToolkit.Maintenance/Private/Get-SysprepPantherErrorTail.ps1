function Get-SysprepPantherErrorTail {
    <#
    .SYNOPSIS
        Devolve as linhas gravadas no setuperr.log do Panther depois de uma posicao.

    .DESCRIPTION
        O setuperr.log so cresce quando o sysprep registra erro (BCK-076). Para mostrar ao
        operador a causa da execucao atual, e nao a de uma execucao anterior, le apenas o
        trecho gravado a partir de Offset (o tamanho do arquivo antes do sysprep) (BCK-078).

        - arquivo ausente ou do mesmo tamanho: nenhuma linha nova;
        - arquivo menor que Offset (recriado): considera o arquivo inteiro.

        Le com FileShare.ReadWrite, porque o sysprep pode manter o log aberto.

    .PARAMETER Path
        Caminho do setuperr.log.

    .PARAMETER Offset
        Tamanho, em bytes, do arquivo antes da execucao.

    .PARAMETER Tail
        Quantidade maxima de linhas devolvidas (as ultimas). Padrao: 12.

    .OUTPUTS
        System.String[]. Linhas novas nao vazias, no maximo Tail.
    #>
    [CmdletBinding()]
    [OutputType([string[]])]
    param(
        [Parameter(Mandatory = $true)]
        [ValidateNotNullOrEmpty()]
        [string]$Path,

        [ValidateRange(0, [long]::MaxValue)]
        [long]$Offset = 0,

        [ValidateRange(1, 1000)]
        [int]$Tail = 12
    )

    if (-not (Test-Path -LiteralPath $Path -PathType Leaf)) {
        return [string[]]@()
    }

    $stream = [System.IO.File]::Open($Path, [System.IO.FileMode]::Open, [System.IO.FileAccess]::Read, [System.IO.FileShare]::ReadWrite)
    try {
        $inicio = if ($stream.Length -lt $Offset) { 0 } else { $Offset }
        if ($stream.Length -eq $inicio) {
            return [string[]]@()
        }
        $null = $stream.Seek($inicio, [System.IO.SeekOrigin]::Begin)
        $leitor = New-Object System.IO.StreamReader($stream, [System.Text.Encoding]::UTF8, $true)
        $texto = $leitor.ReadToEnd()
    }
    finally {
        $stream.Dispose()
    }

    $linhas = @($texto -split "`r?`n" | Where-Object { -not [string]::IsNullOrWhiteSpace($_) })
    if ($linhas.Count -gt $Tail) {
        $linhas = $linhas[($linhas.Count - $Tail)..($linhas.Count - 1)]
    }
    return [string[]]$linhas
}
