"""Fit Horizonte's conditional shape model and write a standard Core ML model."""
import argparse
import shutil
import subprocess
from pathlib import Path

import numpy as np

COLUMNS = 40
RANK = 16
EXAMPLES = 2048
SCENES = ("serra", "represa", "dunas")


def compositions(scene, count, rng):
    """Draw a reproducible synthetic corpus of layered landscape compositions."""
    x = np.linspace(0, 1, COLUMNS)[None, :]
    if scene == "serra":
        heights, amplitudes = [.40, .51, .65, .83], [.090, .085, .085, .075]
        frequencies = [1.10, 2.35, 4.1, 7.3, 12.6]
        weights = [.59, .31, .18, .10, .043]
    elif scene == "represa":
        heights, amplitudes = [.44, .50, .56, .65], [.068, .050, .027, .004]
        frequencies = [.82, 1.8, 3.7, 6.9, 12.8]
        weights = [.64, .34, .17, .08, .035]
    else:
        heights, amplitudes = [.41, .54, .70, .85], [.063, .081, .096, .090]
        frequencies = [.66, 1.3, 2.1, 3.8]
        weights = [.78, .31, .13, .045]

    overall_height = rng.normal(0, .044, (count, 1))
    slope = rng.normal(0, .065, (count, 1))
    layers = []
    for height, amplitude in zip(heights, amplitudes):
        line = height + overall_height + rng.normal(0, .019, (count, 1)) + slope * (x - .5)
        for freq, weight in zip(frequencies, weights):
            phase = rng.uniform(0, 2 * np.pi, (count, 1))
            scale = rng.uniform(.72, 1.34, (count, 1))
            line += amplitude * weight * np.sin(2 * np.pi * freq * scale * x + phase)
        layers.append(line)
    disc_x = rng.uniform(.16, .84, (count, 1))
    disc_y = layers[0].mean(axis=1, keepdims=True) - rng.uniform(.09, .26, (count, 1))
    disc_radius = rng.uniform(.036, .084, (count, 1))
    return np.hstack([*layers, disc_x, disc_y, disc_radius])


def feature(name, width):
    return (f'name: "{name}" type {{ multiArrayType '
            f'{{ shape: {width} dataType: FLOAT32 }} }}')


def export(matrix, schema, destination, protoc):
    outputs, inputs = matrix.shape
    weights = ",".join(format(float(value), ".9g") for value in matrix.flat)
    definition = f"""
    specificationVersion: 1
    description {{
      input {{ {feature("latent", inputs)} }}
      output {{ {feature("composition", outputs)} }}
      metadata {{ shortDescription: "Conditional linear generative model for landscape illustrations"
                 author: "Arisa Imagem" versionString: "1.0" }}
    }}
    neuralNetwork {{ layers {{
      name: "conditional_pca_decoder" input: "latent" output: "composition"
      innerProduct {{ inputChannels: {inputs} outputChannels: {outputs}
                      weights {{ floatValue: [{weights}] }} }}
    }} }}
    """
    result = subprocess.run([protoc, "--proto_path=" + str(schema),
                             "--encode=CoreML.Specification.Model", "Model.proto"],
                            input=definition.encode(), stdout=subprocess.PIPE, check=True)
    destination.parent.mkdir(parents=True, exist_ok=True)
    destination.write_bytes(result.stdout)


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--schema", type=Path, required=True,
                        help="mlmodel/format from apple/coremltools")
    parser.add_argument("--out", type=Path, required=True)
    parser.add_argument("--protoc", default=shutil.which("protoc") or shutil.which("vtkprotoc-pv5.13"))
    args = parser.parse_args()
    rng = np.random.default_rng(20261211)
    blocks = []
    for scene in SCENES:
        training = compositions(scene, EXAMPLES, rng)
        mean = training.mean(axis=0)
        values, vectors = np.linalg.eigh(np.cov(training.T))
        basis = vectors[:, -RANK:][:, ::-1].copy()
        signs = np.sign(basis[np.argmax(np.abs(basis), axis=0), np.arange(RANK)])
        basis *= signs
        projected = basis * np.sqrt(np.maximum(values[-RANK:][::-1], 0))
        blocks.append(np.column_stack([mean, projected]))
        check = compositions(scene, 128, rng)
        centered = check - mean
        reconstructed = centered @ basis @ basis.T
        error = np.sqrt(np.mean((centered - reconstructed)**2))
        baseline = np.sqrt(np.mean(centered**2))
        assert error < .5 * baseline
        print(f"{scene}: {EXAMPLES} training, 128 holdout, RMSE {error:.5f}, mean baseline {baseline:.5f}")
    export(np.hstack(blocks).astype("float32"), args.schema.resolve(), args.out, args.protoc)


if __name__ == "__main__":
    main()
