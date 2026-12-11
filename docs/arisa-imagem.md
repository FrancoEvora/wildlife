# Arisa Imagem 1.0

Aplicativo nativo para iPhone com iOS 17 ou posterior. O instalador baixa pesos diretamente do distribuidor. A geração recebe os parâmetros e devolve um PNG no próprio aparelho. O app solicita acesso de adição a Fotos quando você toca em **Salvar em Fotos**.

## Usar no iPhone

1. No Sideloadly, selecione o iPhone e assine o IPA com sua conta habitual.
2. Em **Paisagens**, escolha cenário e luz e toque em **Gerar imagem**. O modelo Horizonte vem no IPA.
3. Para usar **Livre**, toque em **Baixar modelo**. O pacote tem 1.565.721.769 bytes. Reserve cerca de 4 GB livres durante a instalação. Se preferir baixar em outro dispositivo, transfira o ZIP oficial para Arquivos e escolha **Importar o ZIP oficial de Arquivos**.
4. Depois da instalação, a geração livre também funciona em modo avião. Descreva a cena, escolha a quantidade de passos em **Ajustes de geração** e gere a imagem. O codificador de texto do SD 1.5 funciona melhor em inglês.

O modo Livre mantém a verificação de imagem incluída na distribuição do modelo. Os diretórios de pesos ficam fora do backup do iCloud. Mantenha o app em primeiro plano durante a instalação e a geração. Um download interrompido pode continuar dos bytes já gravados.

## Modelos

| Modo | Origem | Entrada | Saída |
| --- | --- | --- | --- |
| Horizonte | Modelo generativo linear treinado para este app | Cenário, luz e semente | Ilustração PNG de 1024 × 1024 |
| Livre | Stable Diffusion v1.5 pré-treinado, versão Core ML paletizada publicada pela Apple | Descrição, semente e número de passos | Imagem de 512 × 512 |

Horizonte aprende a distribuição de contornos, posição e raio do disco solar para três cenários. O treino ajusta a média e 16 componentes principais por cenário usando 2.048 composições sintéticas por classe. O arquivo `Horizonte.mlmodel` contém 8.313 coeficientes. Recebe um vetor latente de 51 valores e devolve 163 parâmetros de composição. O renderizador Swift aplica a paleta de luz, desenha os contornos e finaliza a imagem. O modelo também roda separadamente em Core ML com esse contrato de entrada e saída.

No conjunto sintético de validação (128 amostras por classe), o erro quadrático médio em raiz para os parâmetros normalizados foi de 0,0223 para serras, 0,0082 para represas e 0,0118 para dunas. Essa métrica avalia a representação das composições dentro desse domínio.

O pacote de geração livre é verificado com SHA-256 antes da extração. A revisão usada é `04a6a0bdd66fb8da470c14e56d762343ef579d88`. [Distribuição e ficha do modelo](https://huggingface.co/apple/coreml-stable-diffusion-v1-5-palettized). [ZIP oficial utilizado pelo app](https://huggingface.co/apple/coreml-stable-diffusion-v1-5-palettized/resolve/04a6a0bdd66fb8da470c14e56d762343ef579d88/coreml-stable-diffusion-v1-5-palettized_split_einsum_v2_compiled.zip).

## Reproduzir

No macOS com Xcode e XcodeGen, execute a partir da raiz do repositório:

```sh
bash arisa-imagem/Validation/build-ipa.sh
```

O script compila para iPhone físico, verifica a plataforma, a arquitetura e a presença do modelo compilado, e empacota um IPA para assinatura no Sideloadly. O fluxo de CI também compila para simulador e exercita o download, a integridade, a geração e a repetibilidade da semente.

Para treinar Horizonte novamente, use Python com NumPy, o compilador `protoc` e as definições do Core ML. O firmware do iPhone e a conta de assinatura não são necessários nesta etapa.

```sh
git clone https://github.com/apple/coremltools.git /tmp/arisa-coremltools
git -C /tmp/arisa-coremltools checkout a207b1a3452eafe02f2d870f486287834af2c82d
python3 arisa-imagem/Training/train.py --schema /tmp/arisa-coremltools/mlmodel/format --out Horizonte.mlmodel
```
