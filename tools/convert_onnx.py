# يحوّل نموذج TEED (رخصة MIT) إلى ONNX لنسخة الويندوز والأندرويد.
# المصدر: https://github.com/xavysp/TEED  — الأوزان: https://huggingface.co/fal-ai/teed
import os
import numpy as np, torch, torch.nn as nn, onnxruntime as ort
from PIL import Image
from skimage import data
import controlnet_aux as ca

det = ca.TEEDdetector.from_pretrained('fal-ai/teed', filename='5_model.pth')
net = det.model.eval().cpu()

class Wrap(nn.Module):
    def __init__(self, g): super().__init__(); self.g = g
    def forward(self, x):                   # x: RGB بقيم 0..255، شكل 1x3x768x768
        edges = self.g(x)
        if not isinstance(edges, (list, tuple)): edges = [edges]
        edge = torch.sigmoid(torch.stack([e[:, :1] for e in edges], 0).mean(0))
        return (1 - edge) * 255.0           # خطوط غامقة على أبيض

wrap = Wrap(net).eval()
out = 'flutter/assets/models/lineart.onnx'
os.makedirs(os.path.dirname(out), exist_ok=True)
torch.onnx.export(wrap, torch.rand(1, 3, 768, 768) * 255, out, input_names=['image'], output_names=['lines'], opset_version=17, do_constant_folding=True)

im = Image.fromarray(data.astronaut()).resize((768, 768))
x = np.asarray(im, np.float32).transpose(2, 0, 1)[None]
with torch.no_grad(): ref = wrap(torch.from_numpy(x))[0, 0].numpy()
got = ort.InferenceSession(out).run(None, {'image': x})[0][0, 0]
print('onnx vs torch mean abs diff:', float(np.abs(ref - got).mean()), 'size', os.path.getsize(out))
