#include <cuda_runtime.h>
#include <iostream>
#include <vector>
#include <fstream>
#include <string>
#include <stdexcept>
#include <chrono>
#include <iomanip>
#include <cstdlib>

using namespace std;

#define CUDA_CHECK(call) do { \
    cudaError_t err = (call); \
    if (err != cudaSuccess) { \
        cerr << "CUDA error at " << __FILE__ << ":" << __LINE__ \
             << " code=" << err << " (" << cudaGetErrorString(err) << ")" << endl; \
        exit(EXIT_FAILURE); \
    } \
} while (0)


void ReaderMatrix(const string& FilePath, int& N, vector<int>& M) {
    ifstream file(FilePath);
    if (!file.is_open()) {
        throw runtime_error("Не удалось открыть файл: " + FilePath);
    }
    file >> N;
    int len = N * N;
    M.resize(len);
    for (int i = 0; i < len; ++i) {
        file >> M[i];
    }
    file.close();
}

void WriterMatrix(const string& FilePath, int N, const vector<int>& M) {
    ofstream file(FilePath);
    if (!file.is_open()) {
        throw runtime_error("Не удалось создать файл: " + FilePath);
    }
    file << N << endl;
    for (int i = 0; i < N; ++i) {
        for (int j = 0; j < N; ++j) {
            file << M[i * N + j] << " ";
        }
        file << endl;
    }
    file.close();
}

void MultiplyMatrixCPU(const vector<int>& A, const vector<int>& B, vector<int>& C, int N) {
    C.assign(N * N, 0);
    for (int i = 0; i < N; ++i) {
        for (int k = 0; k < N; ++k) {
            int a = A[i * N + k];
            for (int j = 0; j < N; ++j) {
                C[i * N + j] += a * B[k * N + j];
            }
        }
    }
}


__global__ void MultiplyMatrixKernel(const int* A, const int* B, int* C, int N) {
    int col = blockIdx.x * blockDim.x + threadIdx.x;
    int row = blockIdx.y * blockDim.y + threadIdx.y;

    if (row < N && col < N) {
        int sum = 0;
        for (int k = 0; k < N; ++k) {
            sum += A[row * N + k] * B[k * N + col];
        }
        C[row * N + col] = sum;
    }
}


float MultiplyMatrixCUDA(const vector<int>& h_A, const vector<int>& h_B,
    vector<int>& h_C, int N,
    int blockX, int blockY) {
    size_t bytes = static_cast<size_t>(N) * N * sizeof(int);

    int* d_A = nullptr;
    int* d_B = nullptr;
    int* d_C = nullptr;

    CUDA_CHECK(cudaMalloc(&d_A, bytes));
    CUDA_CHECK(cudaMalloc(&d_B, bytes));
    CUDA_CHECK(cudaMalloc(&d_C, bytes));

    CUDA_CHECK(cudaMemcpy(d_A, h_A.data(), bytes, cudaMemcpyHostToDevice));
    CUDA_CHECK(cudaMemcpy(d_B, h_B.data(), bytes, cudaMemcpyHostToDevice));

    dim3 block(blockX, blockY);
    dim3 grid((N + block.x - 1) / block.x,
        (N + block.y - 1) / block.y);

    cudaEvent_t start, stop;
    CUDA_CHECK(cudaEventCreate(&start));
    CUDA_CHECK(cudaEventCreate(&stop));

    CUDA_CHECK(cudaEventRecord(start));
    MultiplyMatrixKernel << <grid, block >> > (d_A, d_B, d_C, N);
    CUDA_CHECK(cudaGetLastError());
    CUDA_CHECK(cudaEventRecord(stop));
    CUDA_CHECK(cudaEventSynchronize(stop));

    float kernelMs = 0.0f;
    CUDA_CHECK(cudaEventElapsedTime(&kernelMs, start, stop));

    h_C.resize(static_cast<size_t>(N) * N);
    CUDA_CHECK(cudaMemcpy(h_C.data(), d_C, bytes, cudaMemcpyDeviceToHost));

    CUDA_CHECK(cudaEventDestroy(start));
    CUDA_CHECK(cudaEventDestroy(stop));
    CUDA_CHECK(cudaFree(d_A));
    CUDA_CHECK(cudaFree(d_B));
    CUDA_CHECK(cudaFree(d_C));

    return kernelMs;
}


bool VerifyResults(const vector<int>& ref, const vector<int>& gpu) {
    if (ref.size() != gpu.size()) return false;
    for (size_t i = 0; i < ref.size(); ++i) {
        if (ref[i] != gpu[i]) {
            cerr << "Несовпадение в индексе " << i
                << ": CPU=" << ref[i] << ", GPU=" << gpu[i] << endl;
            return false;
        }
    }
    return true;
}

vector<int> GenerateMatrix(int N, unsigned int seed) {
    vector<int> M(static_cast<size_t>(N) * N);
    for (size_t i = 0; i < M.size(); ++i) {
        seed = seed * 1664525u + 1013904223u;
        M[i] = static_cast<int>(seed % 10);
    }
    return M;
}

int main() {
    try {
        int N = 0;
        vector<int> A, B, C_cpu, C_gpu;

        ReaderMatrix("Matrix_A.txt", N, A);
        int N_B = 0;
        ReaderMatrix("Matrix_B.txt", N_B, B);

        if (N != N_B) {
            throw runtime_error("Размеры матриц A и B не совпадают!");
        }

        cout << "Размер матрицы: " << N << " x " << N << endl;

        auto cpuStart = chrono::high_resolution_clock::now();
        MultiplyMatrixCPU(A, B, C_cpu, N);
        auto cpuEnd = chrono::high_resolution_clock::now();
        chrono::duration<double, milli> cpuMs = cpuEnd - cpuStart;

        float gpuKernelMs = MultiplyMatrixCUDA(A, B, C_gpu, N, 16, 16);

        bool ok = VerifyResults(C_cpu, C_gpu);
        cout << "Проверка корректности (CPU vs GPU): " << (ok ? "OK" : "ОШИБКА") << endl;
        cout << "Время CPU: " << fixed << setprecision(3) << cpuMs.count() << " мс" << endl;
        cout << "Время GPU (ядро, блок 16x16): " << gpuKernelMs << " мс" << endl;

        WriterMatrix("Result_Matrix.txt", N, C_gpu);
        cout << "Результат сохранен в Result_Matrix.txt" << endl << endl;


        cout << "Разные N и конфигурации блоков/сеток" << endl;

        int sizes[] = { 128, 256, 512, 1024 };
        int blocks[][2] = {
            {8, 8},
            {16, 16},
            {32, 8},
            {32, 32}
        };

        cout << left
            << setw(8) << "N"
            << setw(12) << "Block"
            << setw(16) << "Grid"
            << setw(15) << "CPU(ms)"
            << setw(15) << "GPU(ms)"
            << setw(12) << "Ускорение"
            << "Статус" << endl;
        cout << string(95, '-') << endl;

        for (int sz : sizes) {
            vector<int> m_A = GenerateMatrix(sz, 12345u + sz);
            vector<int> m_B = GenerateMatrix(sz, 67890u + sz);
            vector<int> m_C_cpu, m_C_gpu;

            auto t1 = chrono::high_resolution_clock::now();
            MultiplyMatrixCPU(m_A, m_B, m_C_cpu, sz);
            auto t2 = chrono::high_resolution_clock::now();
            double timeCpu = chrono::duration<double, milli>(t2 - t1).count();

            for (int b = 0; b < 4; ++b) {
                int bx = blocks[b][0];
                int by = blocks[b][1];

                float timeGpu = MultiplyMatrixCUDA(m_A, m_B, m_C_gpu, sz, bx, by);
                bool status = VerifyResults(m_C_cpu, m_C_gpu);

                int gx = (sz + bx - 1) / bx;
                int gy = (sz + by - 1) / by;

                string blockStr = to_string(bx) + "x" + to_string(by);
                string gridStr = to_string(gx) + "x" + to_string(gy);
                double speedup = (timeGpu > 0.0f) ? (timeCpu / timeGpu) : 0.0;

                cout << left
                    << setw(8) << sz
                    << setw(12) << blockStr
                    << setw(16) << gridStr
                    << setw(15) << fixed << setprecision(3) << timeCpu
                    << setw(15) << timeGpu
                    << setw(12) << setprecision(2) << speedup
                    << (status ? "OK" : "ОШИБКА") << endl;
            }
            cout << endl;
        }
    }
    catch (const exception& e) {
        cerr << "Ошибка: " << e.what() << endl;
        return 1;
    }

    return 0;
}