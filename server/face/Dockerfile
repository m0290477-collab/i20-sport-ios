FROM python:3.12-slim
WORKDIR /app
RUN pip install --no-cache-dir opencv-python-headless==4.10.0.84 numpy==1.26.4 \
 && python -c "import urllib.request;urllib.request.urlretrieve('https://github.com/opencv/opencv_zoo/raw/main/models/face_detection_yunet/face_detection_yunet_2023mar.onnx','/app/yunet.onnx')"
COPY face.py ./
USER nobody
EXPOSE 8791
HEALTHCHECK --interval=60s --timeout=5s CMD python -c "import urllib.request;urllib.request.urlopen('http://127.0.0.1:8791/health',timeout=3)"
CMD ["python", "face.py"]
